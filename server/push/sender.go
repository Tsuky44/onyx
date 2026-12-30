package push

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"hash/fnv"
	"log"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"project-player/server/webpush"
)

// Message est ce que l'app reçoit et affiche. Le texte est rédigé par le
// serveur, dans la langue de l'appareil : il s'affiche sans joindre le
// serveur, et une app plus ancienne sait montrer une sorte qu'elle ignore.
// Voir contract/push_message.json.
type Message struct {
	Version int  `json:"v"`
	Kind    Kind `json:"kind"`
	// ID est celui de la demande dans le flux que l'app relève
	// (GET /api/requests/feed), pour ne pas l'annoncer deux fois. 0 ailleurs.
	ID    int    `json:"id"`
	Title string `json:"title"`
	Body  string `json:"body"`
	// MediaType : "movie" ou "tv", comme les demandes.
	MediaType string `json:"media_type"`
	// MediaTitle est le nom du film ou de la série, là où Title est une phrase.
	MediaTitle string  `json:"media_title,omitempty"`
	TMDBID     int     `json:"tmdb_id"`
	PosterPath *string `json:"poster_path"`
	// BackdropPath : l'image paysage, que l'iPhone range pour sa carte en direct.
	BackdropPath *string `json:"backdrop_path,omitempty"`

	// La suite ne sert qu'aux apps qui la lisent ; une app d'avant l'ignore.

	// Category choisit le canal (notify.Category).
	Category string `json:"category,omitempty"`
	// Thread : une notification remplace la précédente du même fil.
	Thread string `json:"thread,omitempty"`
	// Route est l'écran à ouvrir (notify.Route…).
	Route    string   `json:"route,omitempty"`
	Steps    []Step   `json:"steps,omitempty"`
	Facts    []Fact   `json:"facts,omitempty"`
	Actions  []Action `json:"actions,omitempty"`
	Progress *int     `json:"progress,omitempty"`
	// Quiet met à jour sans sonner.
	Quiet bool `json:"quiet,omitempty"`
	// NameServer demande au téléphone de dire de quel serveur il s'agit, s'il en
	// suit plusieurs. Lui seul le sait, et connaît le nom qu'on lui a donné.
	NameServer bool `json:"name_server,omitempty"`

	// Passing : un pourcentage que le suivant remplace dans quelques secondes. Il
	// part pour un téléphone allumé, sans réveiller les autres ni les attendre.
	Passing bool `json:"-"`
}

// Step est une étape d'un parcours. At est l'heure, déjà écrite (« 21:17 »),
// vide tant que l'étape n'est pas franchie. State : done, current, todo, failed.
type Step struct {
	Label string `json:"label"`
	At    string `json:"at"`
	State string `json:"state"`
}

// Fact est une ligne du détail.
type Fact struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

// Action est un bouton de la notification.
type Action struct {
	ID    string `json:"id"`
	Label string `json:"label"`
}

// MessageVersion change le jour où une app d'avant ne saurait plus lire.
const MessageVersion = 1

const (
	attempts  = 3
	workers   = 4
	queueSize = 64 // par envoyeur
)

// retryDelay espace les essais ; il double à chaque fois.
var retryDelay = 5 * time.Second

type delivery struct {
	to      Subscription
	payload []byte
	life    time.Duration
	topic   string
	attempt int
	// urgent réveille un téléphone en veille.
	urgent bool
	// once : pas de nouvel essai. Une étape rejouée arriverait après la suivante.
	once bool
}

// Sender envoie les messages en tâche de fond : celui qui annonce n'attend
// jamais le service de push.
type Sender struct {
	db     func() *sql.DB
	key    func() (*webpush.Key, error)
	client *http.Client
	// queues : une par envoyeur. Un appareil garde la sienne, ses messages
	// partent donc dans l'ordre : « 99 % » ne double pas « disponible ».
	queues [workers]chan delivery
}

// NewSender : db et key sont lus à chaque envoi, la base n'étant ouverte
// qu'après la construction.
func NewSender(db func() *sql.DB, key func() (*webpush.Key, error), client *http.Client) *Sender {
	s := &Sender{db: db, key: key, client: client}
	for i := range s.queues {
		s.queues[i] = make(chan delivery, queueSize)
	}
	return s
}

// Send met un message en file pour un appareil.
func (s *Sender) Send(to Subscription, message Message) {
	message.Version = MessageVersion
	payload, err := json.Marshal(message)
	if err != nil {
		log.Printf("push: message illisible: %v", err)
		return
	}
	d := delivery{to: to, payload: payload, life: message.Kind.life(), topic: topicOf(to, message.Thread),
		attempt: 1, urgent: !message.Passing, once: message.Quiet}
	if message.Passing {
		d.life = 0
	}
	s.enqueue(d)
}

// topicOf nomme, pour Apple, la notification que ce message met à jour sur
// place : sans lui, l'iPhone retire l'ancienne et en pose une autre. Le nom est
// un code propre à l'appareil : le fil dit quel film est demandé, et ni le
// relais ni Apple n'ont à le lire.
//
// Rien pour Google : il ne garde que quatre noms par téléphone éteint et freine
// ces messages-là. Android remplace de lui-même, par identifiant.
func topicOf(to Subscription, thread string) string {
	endpoint, err := url.Parse(to.Device.Endpoint)
	if err != nil || thread == "" || !strings.EqualFold(endpoint.Host, RelayHost) {
		return ""
	}
	code := hmac.New(sha256.New, []byte(to.Device.Auth))
	code.Write([]byte(thread))
	return base64.RawURLEncoding.EncodeToString(code.Sum(nil)[:24])
}

func (s *Sender) enqueue(d delivery) {
	line := fnv.New32a()
	_, _ = line.Write([]byte(d.to.Device.Endpoint))
	select {
	case s.queues[line.Sum32()%workers] <- d:
	default:
		// Le service de push ne répond plus depuis longtemps. Le relevé
		// périodique de l'app rattrapera les nouvelles demandes.
		log.Printf("push: file pleine, notification abandonnée")
	}
}

// Run envoie ce qui est en file jusqu'à l'arrêt du serveur.
func (s *Sender) Run(ctx context.Context) {
	var group sync.WaitGroup
	for _, queue := range s.queues {
		group.Go(func() {
			for {
				select {
				case <-ctx.Done():
					return
				case d := <-queue:
					s.deliver(ctx, d)
				}
			}
		})
	}
	group.Wait()
}

func (s *Sender) deliver(ctx context.Context, d delivery) {
	key, err := s.key()
	if err != nil {
		log.Printf("push: clé du serveur illisible: %v", err)
		return
	}
	err = key.Send(ctx, s.client, d.to.Device, d.payload, d.life, d.topic, d.urgent)
	if err == nil || ctx.Err() != nil {
		return
	}
	var refused *webpush.StatusError
	isStatus := errors.As(err, &refused)
	switch {
	// 403 : l'appareil s'est abonné pour une autre clé que celle du serveur
	// (base restaurée). L'app se réabonne à son prochain lancement.
	case errors.Is(err, webpush.ErrGone), isStatus && refused.Status == http.StatusForbidden:
		if err := forget(s.db(), d.to.Device.Endpoint); err != nil {
			log.Printf("push: abonnement mort non effacé: %v", err)
		}
	case isStatus && !refused.Temporary(), d.once, d.attempt >= attempts:
		log.Printf("push: notification abandonnée après %d essai(s): %v", d.attempt, err)
	default:
		delay := retryDelay << (d.attempt - 1)
		d.attempt++
		time.AfterFunc(delay, func() { s.enqueue(d) })
	}
}

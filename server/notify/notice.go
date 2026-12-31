package notify

import (
	"encoding/json"
	"time"

	"project-player/server/push"
)

// StepState dit où en est une étape du parcours d'une demande.
type StepState string

const (
	StepDone    StepState = "done"
	StepCurrent StepState = "current"
	StepTodo    StepState = "todo"
	StepFailed  StepState = "failed"
)

// Step est une étape, avec l'heure où elle a été franchie.
type Step struct {
	Name  Text       `json:"name"`
	At    *time.Time `json:"at,omitempty"`
	State StepState  `json:"state"`
}

// Fact est une ligne du détail : « Qualité · 4K ».
type Fact struct {
	Label Text `json:"label"`
	Value Text `json:"value"`
}

// Action est un bouton. L'app sait quoi faire de son ID et de la Route du
// Notice ; une action qu'elle ne connaît pas n'a pas de bouton.
type Action struct {
	ID    string `json:"id"`
	Label Text   `json:"label"`
}

const (
	ActionOpen    = "open"
	ActionWatch   = "watch"
	ActionApprove = "approve"
	ActionDecline = "decline"
)

// Où mène une notification. L'app en fait un écran.
const (
	RouteTitle       = "title"
	RouteMyRequests  = "my_requests"
	RouteAllRequests = "all_requests"
	RouteTonight     = "tonight"
	RouteHome        = "home"
	RouteList        = "list" // suivi de « :numéro »
	RouteDevices     = "devices"
	RouteAccount     = "account"
	RouteShares      = "shares"
	RouteRetro       = "retro"
	RouteChild       = "child" // suivi de « :numéro »
	RouteAccess      = "access"
	RouteStorage     = "storage"
	RouteReview      = "review"
	RouteCompanion   = "companion"
	RouteActivity    = "activity"
	RouteSettings    = "settings"
)

// Notice est ce qui est arrivé à un compte.
type Notice struct {
	UserID int  `json:"-"`
	Kind   Kind `json:"kind"`
	// Thread réunit ce qui parle de la même chose : une demande n'a qu'une
	// ligne dans la cloche et qu'une notification sur le téléphone, qui
	// changent à chaque étape.
	Thread string `json:"-"`
	// FeedID est le numéro de la demande dans le flux que l'app relève, pour
	// ne pas l'annoncer deux fois. 0 ailleurs.
	FeedID    int    `json:"feed_id,omitempty"`
	Title     Text   `json:"title"`
	Body      Text   `json:"body"`
	MediaType string `json:"media_type,omitempty"`
	// MediaTitle est le nom du film ou de la série : l'écran qui s'ouvre et
	// l'activité en direct de l'iPhone le montrent, là où Title est une phrase.
	MediaTitle string  `json:"media_title,omitempty"`
	TMDBID     int     `json:"tmdb_id,omitempty"`
	PosterPath *string `json:"poster_path,omitempty"`
	// BackdropPath est l'image paysage, le fond de la carte en direct.
	BackdropPath *string `json:"backdrop_path,omitempty"`
	// Requester est le compte qui a demandé, quand ce n'est pas celui qui lit.
	Requester string `json:"requester,omitempty"`
	Route     string `json:"route,omitempty"`
	Steps     []Step `json:"steps,omitempty"`
	Facts     []Fact `json:"facts,omitempty"`
	// Progress va de 0 à 100 ; nil hors d'un téléchargement.
	Progress *int     `json:"progress,omitempty"`
	Actions  []Action `json:"actions,omitempty"`
	// RequestIDs : les lignes du compagnon qu'une décision doit toucher.
	RequestIDs []int `json:"request_ids,omitempty"`
	// Quiet met à jour sans sonner ni redevenir « non lu » : un pourcentage de
	// plus n'est pas une nouvelle.
	Quiet bool `json:"quiet,omitempty"`
	// ShownInApp : l'app ouverte montre déjà la chose à sa façon (l'invitation
	// à une séance) ; l'ordinateur ne la redit pas.
	ShownInApp bool `json:"-"`
	// Unsaid fait avancer le fil sans rien annoncer ni ouvrir de ligne : la suite s'y
	// ajoute.
	Unsaid bool `json:"-"`
	// WaitTold : le compte sait déjà qu'aucune version n'existe encore. Gardé d'une
	// étape à l'autre : chaque recherche sans résultat le redirait.
	WaitTold bool `json:"wait_told,omitempty"`
	// OnCard : les sessions dont l'iPhone vient de le montrer sur sa carte en
	// direct. Une notification le redirait.
	OnCard map[string]bool `json:"-"`
}

// View est un Notice écrit dans une langue, tel que l'app le reçoit dans la
// cloche et dans l'aperçu des réglages.
type View struct {
	ID           int           `json:"id"`
	Kind         Kind          `json:"kind"`
	Category     Category      `json:"category"`
	Thread       string        `json:"thread"`
	Title        string        `json:"title"`
	Body         string        `json:"body"`
	MediaType    string        `json:"media_type"`
	MediaTitle   string        `json:"media_title"`
	TMDBID       int           `json:"tmdb_id"`
	PosterPath   *string       `json:"poster_path"`
	BackdropPath *string       `json:"backdrop_path"`
	Route        string        `json:"route"`
	Steps        []push.Step   `json:"steps"`
	Facts        []push.Fact   `json:"facts"`
	Progress     *int          `json:"progress"`
	Actions      []push.Action `json:"actions"`
	RequestIDs   []int         `json:"request_ids"`
	At           time.Time     `json:"at"`
	Read         bool          `json:"read"`
	// Alert : à annoncer aussi sur l'ordinateur, app ouverte.
	Alert bool `json:"alert"`
	Quiet bool `json:"quiet"`
}

// ViewIn écrit le Notice dans cette langue et ce fuseau.
func (n Notice) ViewIn(lang string, zone *time.Location) View {
	entry, _ := Find(n.Kind)
	view := View{
		Kind: n.Kind, Category: entry.Category, Thread: n.Thread,
		Title: n.Title.In(lang, zone), Body: n.Body.In(lang, zone),
		MediaType: n.MediaType, MediaTitle: n.MediaTitle, TMDBID: n.TMDBID, PosterPath: n.PosterPath,
		BackdropPath: n.BackdropPath, Route: n.Route,
		Steps: []push.Step{}, Facts: []push.Fact{}, Actions: []push.Action{},
		Progress: n.Progress, RequestIDs: n.RequestIDs, Quiet: n.Quiet,
	}
	if view.RequestIDs == nil {
		view.RequestIDs = []int{}
	}
	for _, step := range n.Steps {
		out := push.Step{Label: step.Name.In(lang, zone), State: string(step.State)}
		if step.At != nil {
			out.At = step.At.In(zone).Format("15:04")
		}
		view.Steps = append(view.Steps, out)
	}
	for _, fact := range n.Facts {
		if value := fact.Value.In(lang, zone); value != "" {
			view.Facts = append(view.Facts, push.Fact{Label: fact.Label.In(lang, zone), Value: value})
		}
	}
	for _, action := range n.Actions {
		view.Actions = append(view.Actions, push.Action{ID: action.ID, Label: action.Label.In(lang, zone)})
	}
	return view
}

// maxPushBytes : au-delà, le message chiffré ne passe plus par le relais iPhone
// (MAX_MESSAGE de relay/src).
const maxPushBytes = 2100

// Message en fait une notification de téléphone.
func (n Notice) Message(lang string, zone *time.Location) push.Message {
	view := n.ViewIn(lang, zone)
	message := push.Message{
		Kind: push.Kind(n.Kind), ID: n.FeedID, Title: view.Title, Body: view.Body,
		MediaType: n.MediaType, MediaTitle: n.MediaTitle, TMDBID: n.TMDBID, PosterPath: n.PosterPath,
		BackdropPath: n.BackdropPath,
		Category:     string(view.Category), Thread: n.Thread, Route: n.Route,
		Steps: view.Steps, Facts: view.Facts, Actions: view.Actions,
		Progress: n.Progress, Quiet: n.Quiet,
	}
	// Le détail cède avant le texte : la cloche le garde en entier.
	for _, drop := range []func(){
		func() { message.Facts = nil },
		func() { message.Steps = nil },
		func() { message.Body = shortened(message.Body, 400) },
	} {
		if raw, err := json.Marshal(message); err == nil && len(raw) <= maxPushBytes {
			break
		}
		drop()
	}
	return message
}

func (n Notice) liveCard(lang string, zone *time.Location) push.LiveCard {
	view := n.ViewIn(lang, zone)
	title := n.MediaTitle
	if title == "" {
		title = view.Title
	}
	return push.LiveCard{Thread: n.Thread, Title: title, PosterPath: n.PosterPath, BackdropPath: n.BackdropPath, Steps: view.Steps}
}

func shortened(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return string(runes[:limit]) + "…"
}

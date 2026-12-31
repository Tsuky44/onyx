package notify

import (
	"context"
	"fmt"
	"log"
	"slices"
	"sync"
	"time"

	"project-player/server/i18n"
	"project-player/server/models"
	"project-player/server/push"
)

// Center remet les notifications : à la cloche, puis aux appareils.
type Center struct {
	Store
	User func(userID int) (models.User, error)
	// Send met un message en file pour un téléphone.
	Send func(push.Subscription, push.Message)
	// StartLive lance la carte en direct sur un iPhone qui n'en a pas, et ne fait
	// rien ailleurs. Rend vrai quand le téléphone vient de la recevoir.
	StartLive func(context.Context, push.Subscription, push.LiveCard, time.Time) (bool, error)
	// Watching dit si le compte regarde un film en ce moment.
	Watching func(userID int) bool
	// PushEnabled : l'administrateur peut couper les envois ; la cloche reste.
	PushEnabled func() bool
	Now         func() time.Time

	mu      sync.Mutex
	waiters map[int]chan struct{}
	voices  map[string]voice
}

// Post annonce un Notice à son compte, si son groupe le reçoit. Une erreur est
// journalisée : ce qui vient d'arriver ne doit pas échouer parce qu'on n'a pas
// pu le raconter.
func (c *Center) Post(n Notice) {
	if err := c.post(n); err != nil {
		log.Printf("notify: %s non annoncée au compte %d: %v", n.Kind, n.UserID, err)
	}
}

func (c *Center) post(n Notice) error {
	entry, ok := Find(n.Kind)
	if !ok || n.Thread == "" {
		return fmt.Errorf("notify: bad notice %q", n.Kind)
	}
	user, err := c.User(n.UserID)
	if err != nil {
		return err
	}
	if !entry.Concerns(user) {
		return nil
	}
	settings, err := c.SettingsOf(n.UserID)
	if err != nil {
		return err
	}
	now := c.Now()
	if n.Unsaid {
		if err := c.put(n, delivery{silent: true}, now); err != nil {
			return err
		}
		c.wake(n.UserID)
		return nil
	}
	wanted := settings.Hears(n)
	later := !entry.Urgent && c.hushed(n.UserID, settings, now)
	if err := c.put(n, delivery{
		// Une étape que le groupe ne reçoit pas fait avancer la ligne déjà dans
		// la cloche, sans la redire ni en ouvrir une.
		silent: n.Quiet || !wanted,
		shown:  wanted,
		alert:  wanted && !later && !n.Quiet && !n.ShownInApp,
		held:   wanted && later && !n.Quiet,
	}, now); err != nil {
		return err
	}
	c.wake(n.UserID)
	if !c.PushEnabled() {
		return nil
	}
	devices, err := push.DevicesOf(c.DB(), n.UserID)
	if err != nil {
		return err
	}
	if devices, err = c.sayHere(n, devices); err != nil {
		return err
	}
	told := false
	for _, device := range devices {
		if entry.CurrentOnly && device.Background {
			continue
		}
		if !device.FollowsAccount {
			// Une app d'avant ne connaît que trois sortes, et choisit parmi elles.
			// Le groupe passe quand même d'abord, sauf pour l'idée du soir, qu'il
			// ne reçoit pas au départ et qu'elle a demandée elle-même.
			if kind := legacyKind(n.Kind); kind != "" && !n.Quiet && device.Wants(kind) && (wanted || n.Kind == TonightIdea) {
				message := n.Message(device.Language, settings.Personal.Zone())
				message.Kind = kind
				c.Send(device, message)
				told = true
			}
			continue
		}
		if wanted && !later && !device.Paused {
			c.speaks(n, device, now)
			if !n.OnCard[device.Session] {
				c.Send(device, c.message(n, device.Language, settings))
			}
			told = told || !n.Quiet
		}
	}
	if !told {
		return nil
	}
	return c.noteTold(n.UserID, now)
}

// hushed dit si la personne ne veut pas être dérangée maintenant.
func (c *Center) hushed(userID int, s Settings, now time.Time) bool {
	return s.Personal.quietAt(now) || (s.Personal.NotDuringFilm && c.Watching(userID))
}

// Rings dit si cette annonce ferait sonner un téléphone du compte maintenant.
func (c *Center) Rings(n Notice) (bool, error) {
	_, rings, err := c.ringing(n)
	return rings, err
}

// StartCards lance la carte d'un téléchargement sur les iPhone du compte qui en
// recevraient la notification maintenant. À rappeler à chaque relevé : un
// silence qui se termine laisse alors partir la carte. Rend les sessions qui
// viennent de la recevoir.
func (c *Center) StartCards(ctx context.Context, n Notice) (map[string]bool, error) {
	settings, devices, err := c.listening(n)
	if err != nil {
		return nil, err
	}
	received := map[string]bool{}
	for _, device := range devices {
		fresh, err := c.StartLive(ctx, device, n.liveCard(device.Language, settings.Personal.Zone()), c.Now())
		if err != nil {
			return received, err
		}
		if fresh {
			received[device.Session] = true
		}
	}
	return received, nil
}

// LiveCards écrit la carte d'une demande dans chaque langue du serveur, avec les
// heures du compte.
func (c *Center) LiveCards(n Notice) (map[string]push.LiveCard, error) {
	settings, err := c.SettingsOf(n.UserID)
	if err != nil {
		return nil, err
	}
	cards := map[string]push.LiveCard{}
	for _, language := range i18n.Languages() {
		cards[language] = n.liveCard(language, settings.Personal.Zone())
	}
	return cards, nil
}

// Tick fait avancer la barre d'un téléchargement déjà annoncé, sur les
// téléphones qui savent le suivre de si près. La cloche et les autres attendent
// le palier suivant. Une erreur est journalisée, comme dans Post.
func (c *Center) Tick(n Notice) {
	settings, devices, err := c.listening(n)
	if err != nil {
		log.Printf("notify: %s non suivie pour le compte %d: %v", n.Kind, n.UserID, err)
		return
	}
	n.Quiet = true
	for _, device := range devices {
		if device.LiveProgress {
			message := c.message(n, device.Language, settings)
			message.Passing = true
			c.Send(device, message)
		}
	}
}

// ringing rend les réglages d'un compte, et dit si ce Notice le ferait sonner
// maintenant.
func (c *Center) ringing(n Notice) (Settings, bool, error) {
	entry, ok := Find(n.Kind)
	if !ok || !c.PushEnabled() {
		return Settings{}, false, nil
	}
	settings, err := c.SettingsOf(n.UserID)
	if err != nil {
		return Settings{}, false, err
	}
	return settings, settings.Hears(n) && (entry.Urgent || !c.hushed(n.UserID, settings, c.Now())), nil
}

// listening rend les réglages d'un compte, et ses téléphones qui recevraient ce
// Notice maintenant.
func (c *Center) listening(n Notice) (Settings, []push.Subscription, error) {
	settings, rings, err := c.ringing(n)
	if err != nil || !rings {
		return settings, nil, err
	}
	devices, err := push.DevicesOf(c.DB(), n.UserID)
	if err != nil {
		return settings, nil, err
	}
	devices, err = c.sayHere(n, slices.DeleteFunc(devices, func(device push.Subscription) bool {
		return device.Paused || !device.FollowsAccount
	}))
	return settings, devices, err
}

// Receives dit si cette sorte est dans le groupe du compte.
func (c *Center) Receives(userID int, kind Kind) (bool, error) {
	entry, ok := Find(kind)
	if !ok {
		return false, fmt.Errorf("notify: unknown kind %q", kind)
	}
	settings, err := c.SettingsOf(userID)
	return err == nil && settings.Receives(entry), err
}

// GoodMoment dit si une annonce que personne n'attend peut partir maintenant :
// le compte la reçoit, rien ne le fait taire, et son téléphone n'a pas sonné
// depuis rest. Sinon, à celui qui la propose de repasser plus tard.
func (c *Center) GoodMoment(userID int, kind Kind, now time.Time, rest time.Duration) (bool, error) {
	entry, ok := Find(kind)
	if !ok {
		return false, fmt.Errorf("notify: unknown kind %q", kind)
	}
	settings, err := c.SettingsOf(userID)
	if err != nil {
		return false, err
	}
	wanted := settings.Receives(entry)
	if !wanted {
		// Une app d'avant l'a peut-être demandée elle-même.
		devices, err := push.DevicesOf(c.DB(), userID)
		if err != nil {
			return false, err
		}
		wanted = slices.ContainsFunc(devices, func(device push.Subscription) bool {
			return !device.FollowsAccount && device.Wants(legacyKind(kind))
		})
	}
	if !wanted || c.hushed(userID, settings, now) {
		return false, nil
	}
	last, err := c.lastTold(userID)
	return err == nil && now.Sub(last) >= rest, err
}

// message : sans regroupement, chaque étape est une notification à part.
func (c *Center) message(n Notice, lang string, s Settings) push.Message {
	message := phoneMessage(n, lang, s)
	if !s.Personal.GroupByTitle {
		message.Thread = n.Thread + "|" + string(n.Kind)
	}
	return message
}

// phoneMessage écrit un Notice pour un téléphone qui suit ces réglages.
func phoneMessage(n Notice, lang string, s Settings) push.Message {
	message := n.Message(lang, s.Personal.Zone())
	message.NameServer = s.Group.NameServer != nil && *s.Group.NameServer
	return message
}

// legacyKind est le nom qu'une app d'avant donne à cette sorte.
func legacyKind(kind Kind) push.Kind {
	switch kind {
	case NewRequest:
		return push.KindNewRequest
	case RequestApproved, RequestDeclined, RequestReady:
		return push.KindRequestUpdate
	case TonightIdea:
		return push.KindTonightIdea
	}
	return ""
}

// SendTo envoie un Notice à un seul téléphone, que le groupe le reçoive ou non :
// « M'envoyer cet exemple ».
func (c *Center) SendTo(device push.Subscription, n Notice, s Settings) {
	c.Send(device, phoneMessage(n, device.Language, s))
}

// ReleaseHeld envoie ce qui attendait la fin du silence ou du film : tel quel
// quand il n'y a qu'une chose, en résumé au-delà.
func (c *Center) ReleaseHeld() error {
	rows, err := c.rows(`held = 1 ORDER BY user_id, updated_at DESC`)
	if err != nil {
		return err
	}
	byUser := map[int][]inboxRow{}
	for _, row := range rows {
		byUser[row.Notice.UserID] = append(byUser[row.Notice.UserID], row)
	}
	for userID, waiting := range byUser {
		settings, err := c.SettingsOf(userID)
		if err != nil {
			return err
		}
		if c.hushed(userID, settings, c.Now()) {
			continue
		}
		// Oubliées avant l'envoi : mieux vaut en perdre une que réveiller deux
		// fois quelqu'un.
		if _, err := c.DB().Exec(`UPDATE notification_inbox SET held = 0 WHERE user_id = ? AND held = 1`, userID); err != nil {
			return fmt.Errorf("notify: release held of user %d: %w", userID, err)
		}
		// Lue entre-temps dans la cloche, elle n'est plus une nouvelle.
		// Passée à une étape que le groupe ne reçoit pas, non plus.
		waiting = slices.DeleteFunc(waiting, func(row inboxRow) bool {
			return row.Read || !settings.Hears(row.Notice)
		})
		if len(waiting) == 0 || !c.PushEnabled() {
			continue
		}
		devices, err := push.DevicesOf(c.DB(), userID)
		if err != nil {
			return err
		}
		told := false
		for _, device := range devices {
			if !device.FollowsAccount || device.Paused {
				continue
			}
			var here []inboxRow
			for _, row := range waiting {
				told, err := c.toldByAnother(row.Notice, device)
				if err != nil {
					return err
				}
				if !told {
					here = append(here, row)
				}
			}
			if len(here) == 0 {
				continue
			}
			told = true
			if len(here) == 1 {
				c.Send(device, c.message(here[0].Notice, device.Language, settings))
				continue
			}
			c.Send(device, phoneMessage(summary(here), device.Language, settings))
		}
		if told {
			if err := c.noteTold(userID, c.Now()); err != nil {
				return err
			}
		}
	}
	return nil
}

// summaryLines : ce qu'une notification dépliée montre sans défiler.
const summaryLines = 4

func summary(rows []inboxRow) Notice {
	lines := make([]Text, 0, summaryLines+1)
	for i, row := range rows {
		if i == summaryLines {
			lines = append(lines, Say(i18n.Key("et {0} de plus"), len(rows)-summaryLines))
			break
		}
		// La première ligne du corps : le motif d'un refus n'a pas sa place dans
		// un résumé.
		lines = append(lines, row.Notice.Title)
	}
	return Notice{
		// La sorte la plus récente donne le canal et l'icône.
		Kind: rows[0].Notice.Kind, Thread: "summary", Route: RouteHome,
		Title: Say(i18n.Key("Pendant ce temps : {0} notifications"), len(rows)),
		Body:  Join("\n", lines...),
	}
}

// Run libère ce qui attend et vide la cloche des vieilles lignes, jusqu'à
// l'arrêt du serveur.
func (c *Center) Run(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	pruned := time.Time{}
	for {
		if err := c.ReleaseHeld(); err != nil {
			log.Printf("notify: %v", err)
		}
		if now := c.Now(); now.Sub(pruned) > 6*time.Hour {
			if err := c.Prune(now); err != nil {
				log.Printf("notify: %v", err)
			} else {
				pruned = now
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// MarkRead marque lues des lignes de la cloche, sur tous les appareils.
func (c *Center) MarkRead(userID int, ids []int) error {
	if err := c.markRead(userID, ids); err != nil {
		return err
	}
	c.wake(userID)
	return nil
}

func (c *Center) wake(userID int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if waiter, ok := c.waiters[userID]; ok {
		close(waiter)
		delete(c.waiters, userID)
	}
}

func (c *Center) waiter(userID int) <-chan struct{} {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.waiters == nil {
		c.waiters = map[int]chan struct{}{}
	}
	waiter, ok := c.waiters[userID]
	if !ok {
		waiter = make(chan struct{})
		c.waiters[userID] = waiter
	}
	return waiter
}

// WaitBell attend que la cloche dépasse after, au plus timeout, puis la rend.
func (c *Center) WaitBell(ctx context.Context, userID int, after int64, timeout time.Duration, lang string, zone *time.Location) (Bell, error) {
	deadline := time.NewTimer(timeout)
	defer deadline.Stop()
	for {
		// Pris avant de lire : une ligne écrite entre les deux réveille quand même.
		changed := c.waiter(userID)
		revision, err := c.revision(userID)
		if err != nil {
			return Bell{}, err
		}
		if revision != after {
			return c.BellOf(userID, lang, zone)
		}
		select {
		case <-changed:
		case <-deadline.C:
			return c.BellOf(userID, lang, zone)
		case <-ctx.Done():
			return Bell{}, ctx.Err()
		}
	}
}

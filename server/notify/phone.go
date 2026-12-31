package notify

import (
	"fmt"
	"slices"
	"strings"
	"time"

	"project-player/server/push"
)

// Un téléphone peut suivre plusieurs comptes du même serveur. Deux
// administrateurs y recevaient chacun la même demande : deux notifications, deux
// cartes (ADR 2026-12-31-fytroz-un-telephone-une-annonce).

// voice est le compte qui a montré un téléchargement sur un téléphone. Changer de
// compte dans l'app ne passe pas la main : la barre du premier resterait figée
// sous celle du second. En mémoire : un redémarrage au même moment est rare.
type voice struct {
	userID int
	at     time.Time
}

// voiceLife : au-delà, le téléchargement est fini ou oublié.
const voiceLife = 24 * time.Hour

func (c *Center) speaks(n Notice, device push.Subscription, now time.Time) {
	if device.Phone == "" || !downloading(n.Kind) {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.voices == nil {
		c.voices = map[string]voice{}
	}
	for key, old := range c.voices {
		if now.Sub(old.at) > voiceLife {
			delete(c.voices, key)
		}
	}
	c.voices[device.Phone+"|"+n.Thread] = voice{n.UserID, now}
}

// speaker rend le compte qui a la parole sur ce fil ; 0 : personne encore.
func (c *Center) speaker(phone, thread string, now time.Time) int {
	c.mu.Lock()
	defer c.mu.Unlock()
	if known := c.voices[phone+"|"+thread]; now.Sub(known.at) <= voiceLife {
		return known.userID
	}
	return 0
}

// sayHere garde les téléphones sur lesquels ce compte est celui qui doit parler.
func (c *Center) sayHere(n Notice, devices []push.Subscription) ([]push.Subscription, error) {
	var out []push.Subscription
	for _, device := range devices {
		told, err := c.toldByAnother(n, device)
		if err != nil {
			return nil, err
		}
		if !told {
			out = append(out, device)
		}
	}
	return out, nil
}

// toldByAnother dit si un autre compte de ce téléphone y annonce la même chose.
func (c *Center) toldByAnother(n Notice, device push.Subscription) (bool, error) {
	entry, ok := Find(n.Kind)
	request := strings.HasPrefix(n.Thread, requestThread)
	// « Demande envoyée » ne va qu'à qui vient de demander.
	if !ok || device.Phone == "" || n.Kind == RequestSent || (!request && entry.Category != CategoryAdmin) {
		return false, nil
	}
	others, err := push.OthersOnPhone(c.DB(), device)
	if err != nil || len(others) == 0 {
		return false, err
	}
	cards, err := push.CardsOnPhone(c.DB(), device.Phone)
	if err != nil {
		return false, err
	}
	speaker := c.speaker(device.Phone, n.Thread, c.Now())
	for _, other := range others {
		if other.Paused || !other.FollowsAccount {
			continue
		}
		user, err := c.User(other.UserID)
		if err != nil {
			return false, fmt.Errorf("notify: other account of the phone: %w", err)
		}
		if n.Kind == NewRequest && strings.EqualFold(user.Username, n.Requester) {
			// Qui vient de demander n'a pas à l'apprendre par un autre de ses comptes.
			return true, nil
		}
		if !entry.Concerns(user) || !speaksBefore(other, device, speaker, cards) {
			continue
		}
		settings, err := c.SettingsOf(other.UserID)
		if err != nil {
			return false, err
		}
		tells := settings.Receives(entry)
		if request {
			// Sa carte montre toute l'avancée, même ce que son groupe ne reçoit pas.
			tells = tells || (cards[other.Session] && downloading(n.Kind))
			if tells {
				tells, err = c.follows(other.UserID, n)
			}
		}
		if tells || err != nil {
			return tells, err
		}
	}
	return false, nil
}

// follows dit si ce compte suit lui aussi la demande dont parle n.
func (c *Center) follows(userID int, n Notice) (bool, error) {
	last, _, open, err := c.Last(userID, n.Thread)
	if err != nil || !open {
		return false, err
	}
	// Le même titre, demandé puis servi il y a des jours : une autre demande.
	return !Ended(last.Kind) || slices.ContainsFunc(last.RequestIDs, func(id int) bool {
		return slices.Contains(n.RequestIDs, id)
	}), nil
}

func downloading(kind Kind) bool {
	return kind == RequestProgress || kind == RequestStalled || kind == RequestImporting
}

// speaksBefore range deux comptes d'un téléphone : celui qui y montre déjà ce
// téléchargement, puis celui dont la carte est là, puis celui que l'app montre,
// puis le plus ancien.
func speaksBefore(a, b push.Subscription, speaker int, cards map[string]bool) bool {
	if (a.UserID == speaker) != (b.UserID == speaker) {
		return a.UserID == speaker
	}
	if cards[a.Session] != cards[b.Session] {
		return cards[a.Session]
	}
	if a.Background != b.Background {
		return b.Background
	}
	return a.UserID < b.UserID
}

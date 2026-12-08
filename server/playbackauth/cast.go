package playbackauth

import "time"

// Tickets de diffusion : un téléphone envoie la lecture à un Chromecast ou à
// une Apple TV par AirPlay, qui va chercher le flux lui-même avec le ticket
// dans l'URL. Voir docs/adr/2026-12-08-fytroz-diffusion-cast-et-airplay.md.
//
// Un ticket de lecture ne vit que si l'app le renouvelle toutes les cinq
// minutes. Pendant une diffusion, l'iPhone verrouillé suspend l'app : le
// téléviseur aurait été coupé au bout d'un quart d'heure. Ici, c'est la
// lecture elle-même qui le tient en vie : chaque requête de flux du récepteur
// repousse l'échéance de CastIdle, sans dépasser CastLimit depuis sa
// délivrance. Il reste celui d'un compte et d'un média, et révocable.

// CastIdle est ce qu'un récepteur peut rester sans rien demander (une pause,
// téléphone endormi) avant que le ticket tombe.
const CastIdle = 30 * time.Minute

// CastLimit borne la vie d'un ticket de diffusion, quoi qu'il lise : un long
// film et ses pauses tiennent, un ticket oublié sur un téléviseur ne vit pas
// indéfiniment.
const CastLimit = 8 * time.Hour

// castRecheck est l'intervalle auquel une réponse déjà ouverte revient au
// store : c'est ce retour qui repousse l'échéance pendant un long transfert.
const castRecheck = time.Minute

// IssueCast délivre à userID un ticket de diffusion de mediaID.
func (s *Store) IssueCast(userID, mediaID int) (string, Ticket, error) {
	if userID <= 0 || mediaID <= 0 {
		return "", Ticket{}, ErrDenied
	}
	ticket := Ticket{
		UserID:   userID,
		MediaID:  mediaID,
		ttl:      CastIdle,
		sliding:  true,
		notAfter: s.now().Add(CastLimit),
	}
	return s.issue(ticket, func(t Ticket) bool { return t.UserID == userID }, 32)
}

// capped borne deadline à notAfter, quand le ticket en a un.
func (t Ticket) capped(deadline time.Time) time.Time {
	if !t.notAfter.IsZero() && deadline.After(t.notAfter) {
		return t.notAfter
	}
	return deadline
}

// trustUntil est le moment jusqu'où GuardWriter peut se fier à ce qu'il a
// validé. Un ticket glissant y revient souvent, pour que le transfert en cours
// repousse lui-même l'échéance.
func (t Ticket) trustUntil(now time.Time) time.Time {
	if t.sliding {
		if recheck := now.Add(castRecheck); recheck.Before(t.ExpiresAt) {
			return recheck
		}
	}
	return t.ExpiresAt
}

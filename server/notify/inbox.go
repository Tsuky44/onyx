package notify

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"time"
)

const (
	// InboxDays : au-delà, une ligne quitte la cloche.
	InboxDays = 14
	// WaitDays : une demande sans version garde son fil jusque-là, hors de la
	// cloche. Du cinéma à la sortie numérique, il passe des mois.
	WaitDays = 180
	// inboxLimit borne ce qu'une lecture rend.
	inboxLimit = 100
)

// inboxRow est une ligne de la cloche.
type inboxRow struct {
	ID     int
	Notice Notice
	Rev    int64
	Shown  bool
	Alert  bool
	Held   bool
	Read   bool
	At     time.Time
}

const inboxColumns = `id, user_id, thread, notice, rev, shown, alert, held, read, updated_at`

func scanInbox(row interface{ Scan(...any) error }) (inboxRow, error) {
	var r inboxRow
	var raw string
	var at int64
	if err := row.Scan(&r.ID, &r.Notice.UserID, &r.Notice.Thread, &raw, &r.Rev, &r.Shown, &r.Alert, &r.Held, &r.Read, &at); err != nil {
		return r, err
	}
	r.At = time.Unix(at, 0)
	if err := json.Unmarshal([]byte(raw), &r.Notice); err != nil {
		return r, fmt.Errorf("notify: decode notice %d: %w", r.ID, err)
	}
	return r, nil
}

// delivery dit comment une ligne s'écrit dans la cloche.
type delivery struct {
	// silent garde ce que la ligne avait : visible ou non, lue ou non, en attente
	// ou non.
	silent bool
	shown  bool
	alert  bool
	held   bool
}

// put écrit la ligne du fil, à la place de la précédente.
func (s Store) put(n Notice, d delivery, now time.Time) error {
	raw, err := json.Marshal(n)
	if err != nil {
		return fmt.Errorf("notify: encode notice: %w", err)
	}
	if _, err := s.DB().Exec(`INSERT INTO notification_inbox
			(user_id, thread, kind, notice, rev, shown, alert, held, read, updated_at)
		VALUES (?1, ?2, ?3, ?4, (SELECT COALESCE(MAX(rev), 0) + 1 FROM notification_inbox), ?5, ?6, ?7, 0, ?8)
		ON CONFLICT (user_id, thread) DO UPDATE SET kind = excluded.kind, notice = excluded.notice,
			rev = excluded.rev,
			shown = CASE WHEN ?9 THEN MAX(shown, excluded.shown) ELSE excluded.shown END,
			alert = excluded.alert,
			held = CASE WHEN ?9 THEN held ELSE excluded.held END,
			read = CASE WHEN ?9 THEN read ELSE 0 END,
			updated_at = excluded.updated_at`,
		n.UserID, n.Thread, n.Kind, string(raw), d.shown, d.alert, d.held, now.Unix(), d.silent); err != nil {
		return fmt.Errorf("notify: write inbox: %w", err)
	}
	return nil
}

// DropFollowed oublie les demandes des autres que ce compte ne suit plus : rien
// ne les ferait plus avancer.
func (s Store) DropFollowed(userID int) error {
	const followed = `FROM notification_inbox WHERE user_id = ?1 AND thread LIKE 'request:%'
		AND kind NOT IN (?2, ?3) AND COALESCE(json_extract(notice, '$.requester'), '') <> ''`
	// Lu d'abord : un relevé passe toutes les quatre secondes, et une écriture à
	// vide ferait attendre les autres.
	var some bool
	err := s.DB().QueryRow(`SELECT EXISTS (SELECT 1 `+followed+`)`, userID, RequestReady, RequestDeclined).Scan(&some)
	if err == nil && some {
		_, err = s.DB().Exec(`DELETE `+followed, userID, RequestReady, RequestDeclined)
	}
	if err != nil {
		return fmt.Errorf("notify: drop followed requests: %w", err)
	}
	return nil
}

// noteTold retient que le téléphone du compte vient de sonner.
func (s Store) noteTold(userID int, now time.Time) error {
	if _, err := s.DB().Exec(`INSERT INTO notification_state (key, value) VALUES (?1, ?2)
		ON CONFLICT (key) DO UPDATE SET value = excluded.value`, toldKey(userID), now.Unix()); err != nil {
		return fmt.Errorf("notify: note last push: %w", err)
	}
	return nil
}

// lastTold rend quand il a sonné pour la dernière fois, ou une date lointaine.
func (s Store) lastTold(userID int) (time.Time, error) {
	var at int64
	err := s.DB().QueryRow(`SELECT value FROM notification_state WHERE key = ?`, toldKey(userID)).Scan(&at)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return time.Time{}, fmt.Errorf("notify: read last push: %w", err)
	}
	return time.Unix(at, 0), nil
}

func toldKey(userID int) string { return fmt.Sprintf("told:%d", userID) }

// Last rend le dernier Notice de ce fil, et quand il a été écrit.
func (s Store) Last(userID int, thread string) (Notice, time.Time, bool, error) {
	row, err := scanInbox(s.DB().QueryRow(`SELECT `+inboxColumns+` FROM notification_inbox
		WHERE user_id = ? AND thread = ?`, userID, thread))
	if errors.Is(err, sql.ErrNoRows) {
		return Notice{}, time.Time{}, false, nil
	}
	if err != nil {
		return Notice{}, time.Time{}, false, fmt.Errorf("notify: read thread: %w", err)
	}
	return row.Notice, row.At, true, nil
}

func (s Store) rows(where string, args ...any) ([]inboxRow, error) {
	rows, err := s.DB().Query(`SELECT `+inboxColumns+` FROM notification_inbox WHERE `+where, args...)
	if err != nil {
		return nil, fmt.Errorf("notify: read inbox: %w", err)
	}
	defer rows.Close()
	var out []inboxRow
	for rows.Next() {
		row, err := scanInbox(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, row)
	}
	return out, rows.Err()
}

// Bell est la cloche d'un compte.
type Bell struct {
	// Revision est à redonner pour attendre la suite.
	Revision int64  `json:"revision"`
	Items    []View `json:"items"`
}

// BellOf rend la cloche d'un compte, la plus récente d'abord.
func (s Store) BellOf(userID int, lang string, zone *time.Location) (Bell, error) {
	bell := Bell{Items: []View{}}
	revision, err := s.revision(userID)
	if err != nil {
		return bell, err
	}
	bell.Revision = revision
	rows, err := s.rows(`user_id = ? AND shown = 1 ORDER BY updated_at DESC, id DESC LIMIT ?`, userID, inboxLimit)
	if err != nil {
		return bell, err
	}
	for _, row := range rows {
		view := row.Notice.ViewIn(lang, zone)
		view.ID, view.At, view.Read, view.Alert = row.ID, row.At.UTC(), row.Read, row.Alert
		bell.Items = append(bell.Items, view)
	}
	return bell, nil
}

func (s Store) revision(userID int) (int64, error) {
	var revision int64
	if err := s.DB().QueryRow(`SELECT COALESCE(MAX(rev), 0) FROM notification_inbox WHERE user_id = ?`, userID).
		Scan(&revision); err != nil {
		return 0, fmt.Errorf("notify: read revision: %w", err)
	}
	return revision, nil
}

// markRead marque lues les lignes données, ou toutes quand ids est vide.
func (s Store) markRead(userID int, ids []int) error {
	raw, err := json.Marshal(ids)
	if err != nil {
		return fmt.Errorf("notify: encode ids: %w", err)
	}
	if _, err := s.DB().Exec(`UPDATE notification_inbox
		SET read = 1, rev = (SELECT COALESCE(MAX(rev), 0) + 1 FROM notification_inbox)
		WHERE user_id = ?1 AND read = 0 AND (?2 OR id IN (SELECT value FROM json_each(?3)))`,
		userID, len(ids) == 0, string(raw)); err != nil {
		return fmt.Errorf("notify: mark read: %w", err)
	}
	return nil
}

// Prune retire ce qui est trop vieux pour la cloche.
func (s Store) Prune(now time.Time) error {
	old, forgotten := now.AddDate(0, 0, -InboxDays).Unix(), now.AddDate(0, 0, -WaitDays).Unix()
	if _, err := s.DB().Exec(`DELETE FROM notification_inbox
		WHERE updated_at < ?1 AND (kind NOT IN (?2, ?3) OR updated_at < ?4)`,
		old, RequestWaiting, RequestNotFound, forgotten); err != nil {
		return fmt.Errorf("notify: prune inbox: %w", err)
	}
	if _, err := s.DB().Exec(`UPDATE notification_inbox SET shown = 0 WHERE updated_at < ? AND shown = 1`, old); err != nil {
		return fmt.Errorf("notify: hide old waits: %w", err)
	}
	return nil
}

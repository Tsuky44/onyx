package notify

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

// Choices dit, sorte par sorte, ce qui est dans un groupe. Une sorte absente (le
// serveur l'a apprise depuis) suit [Entry.Default].
type Choices map[Kind]bool

// known retire les sortes que ce serveur ne connaît pas.
func (c Choices) known() Choices {
	out := Choices{}
	for kind, on := range c {
		if _, ok := Find(kind); ok {
			out[kind] = on
		}
	}
	return out
}

// has dit si la sorte est choisie.
func (c Choices) has(entry Entry) bool {
	if on, chosen := c[entry.Kind]; chosen {
		return on
	}
	return entry.Default && !(entry.Category == CategoryAdmin && c.refusesAdmin())
}

// refusesAdmin dit si le groupe a répondu non à toute la famille
// « Administration ». Une sorte apprise depuis n'y entre pas d'elle-même : ses
// comptes qui administrent recevraient ce que le groupe leur évite.
func (c Choices) refusesAdmin() bool {
	refused := false
	for _, entry := range catalog {
		if entry.Category != CategoryAdmin {
			continue
		}
		on, chosen := c[entry.Kind]
		if on {
			return false
		}
		refused = refused || chosen
	}
	return refused
}

// complete donne une réponse pour chaque sorte du catalogue.
func (c Choices) complete() Choices {
	out := Choices{}
	for _, entry := range catalog {
		out[entry.Kind] = c.has(entry)
	}
	return out
}

// Group est un groupe de notifications : ses comptes reçoivent les sortes qui
// sont dedans, partout, et aucune autre (ADR
// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes).
type Group struct {
	ID int `json:"id"`
	// Name est vide pour le groupe créé avec le serveur, que l'app nomme dans
	// sa langue tant que personne ne l'a renommé.
	Name string `json:"name"`
	// Kinds est complet en lecture. En écriture, une sorte absente ne change
	// pas : l'app ne montre pas celles que ce serveur ne peut pas annoncer.
	Kinds Choices `json:"kinds"`
	// IsDefault : les nouveaux comptes y entrent.
	IsDefault bool `json:"is_default"`
	// NameServer : un téléphone qui suit plusieurs serveurs écrit d'où vient
	// chaque notification. Toujours là en lecture ; en écriture, nil (une app
	// d'avant) ne change rien.
	NameServer *bool `json:"name_server"`
	Members    []int `json:"members"`
}

// Personal est ce que la personne règle pour elle-même : le moment, jamais les
// sortes, que son groupe décide.
type Personal struct {
	QuietOn bool `json:"quiet_on"`
	// QuietFrom et QuietTo : « 23:00 », dans le fuseau de la personne.
	QuietFrom string `json:"quiet_from"`
	QuietTo   string `json:"quiet_to"`
	// NotDuringFilm garde les notifications pour la fin du film.
	NotDuringFilm bool `json:"not_during_film"`
	// GroupByTitle : une seule notification par titre, qui évolue.
	GroupByTitle bool `json:"group_by_title"`
	// UTCOffset, en minutes, est celui du dernier appareil qui a réglé ; nil :
	// l'heure du serveur.
	UTCOffset *int `json:"utc_offset"`
}

func newPersonal() Personal {
	return Personal{QuietFrom: "23:00", QuietTo: "08:00", NotDuringFilm: true, GroupByTitle: true}
}

// ErrInvalid : des réglages que l'app n'aurait pas dû envoyer.
var ErrInvalid = errors.New("notify: invalid settings")

func (p Personal) validate() error {
	if p.UTCOffset != nil && (*p.UTCOffset < -14*60 || *p.UTCOffset > 14*60) {
		return ErrInvalid
	}
	if _, ok := minuteOf(p.QuietFrom); !ok {
		return ErrInvalid
	}
	if _, ok := minuteOf(p.QuietTo); !ok {
		return ErrInvalid
	}
	return nil
}

// Zone est le fuseau de la personne.
func (p Personal) Zone() *time.Location {
	if p.UTCOffset == nil {
		return time.Local
	}
	return time.FixedZone("", *p.UTCOffset*60)
}

// quietAt dit si la plage de silence couvre cet instant. Elle passe minuit.
func (p Personal) quietAt(now time.Time) bool {
	from, okFrom := minuteOf(p.QuietFrom)
	to, okTo := minuteOf(p.QuietTo)
	if !p.QuietOn || !okFrom || !okTo {
		return false
	}
	local := now.In(p.Zone())
	minute := local.Hour()*60 + local.Minute()
	if from <= to {
		return minute >= from && minute < to
	}
	return minute >= from || minute < to
}

func minuteOf(clock string) (int, bool) {
	at, err := time.Parse("15:04", clock)
	if err != nil {
		return 0, false
	}
	return at.Hour()*60 + at.Minute(), true
}

// Settings est ce qui s'applique à un compte.
type Settings struct {
	Group    Group
	Personal Personal
}

// Receives dit si cette sorte arrive au compte : elle est dans son groupe, ou elle
// n'y est pas.
func (s Settings) Receives(entry Entry) bool { return s.Group.Kinds.has(entry) }

// Hears dit si ce Notice arrive au compte. L'étape de la demande d'un autre porte
// la même sorte que celle des siennes : il faut aussi que le groupe les suive.
func (s Settings) Hears(n Notice) bool {
	entry, ok := Find(n.Kind)
	if !ok || !s.Receives(entry) {
		return false
	}
	if n.Requester == "" || !strings.HasPrefix(n.Thread, requestThread) {
		return true
	}
	followed, ok := Find(RequestsFollowed)
	return ok && s.Receives(followed)
}

// Store lit et écrit les réglages, les groupes et la cloche.
type Store struct {
	DB func() *sql.DB
}

// ErrNotFound : ce groupe n'existe pas.
var ErrNotFound = errors.New("notify: not found")

// ErrDefaultGroup : le groupe par défaut ne se supprime pas.
var ErrDefaultGroup = errors.New("notify: default group")

const groupColumns = `g.id, g.name, g.kinds, g.is_default, g.name_server`

func scanGroup(row interface{ Scan(...any) error }) (Group, error) {
	var g Group
	var raw string
	var nameServer bool
	if err := row.Scan(&g.ID, &g.Name, &raw, &g.IsDefault, &nameServer); err != nil {
		return Group{}, err
	}
	g.NameServer = &nameServer
	choices, err := decodeChoices(raw)
	g.Kinds, g.Members = choices.complete(), []int{}
	return g, err
}

func decodeChoices(raw string) (Choices, error) {
	out := Choices{}
	if err := json.Unmarshal([]byte(raw), &out); err != nil {
		return nil, fmt.Errorf("notify: decode group kinds: %w", err)
	}
	return out.known(), nil
}

// SettingsOf rend les réglages d'un compte. Sans ligne à lui dans un groupe, il
// est dans celui par défaut.
func (s Store) SettingsOf(userID int) (Settings, error) {
	out := Settings{Personal: newPersonal()}
	group, err := scanGroup(s.DB().QueryRow(`SELECT `+groupColumns+` FROM notification_groups g
		WHERE g.id = COALESCE((SELECT group_id FROM notification_members WHERE user_id = ?),
			(SELECT id FROM notification_groups WHERE is_default = 1))`, userID))
	if err != nil {
		return out, fmt.Errorf("notify: group of user %d: %w", userID, err)
	}
	out.Group = group
	var offset sql.NullInt64
	p := &out.Personal
	err = s.DB().QueryRow(`SELECT quiet_on, quiet_from, quiet_to, not_during_film, group_by_title, utc_offset
		FROM notification_settings WHERE user_id = ?`, userID).Scan(&p.QuietOn, &p.QuietFrom, &p.QuietTo,
		&p.NotDuringFilm, &p.GroupByTitle, &offset)
	if errors.Is(err, sql.ErrNoRows) {
		return out, nil
	}
	if err != nil {
		return out, fmt.Errorf("notify: settings of user %d: %w", userID, err)
	}
	if offset.Valid {
		minutes := int(offset.Int64)
		p.UTCOffset = &minutes
	}
	return out, nil
}

// SavePersonal enregistre les réglages d'un compte.
func (s Store) SavePersonal(userID int, p Personal) error {
	if err := p.validate(); err != nil {
		return err
	}
	if _, err := s.DB().Exec(`INSERT INTO notification_settings
			(user_id, quiet_on, quiet_from, quiet_to, not_during_film, group_by_title, utc_offset)
		VALUES (?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT (user_id) DO UPDATE SET
			quiet_on = excluded.quiet_on, quiet_from = excluded.quiet_from, quiet_to = excluded.quiet_to,
			not_during_film = excluded.not_during_film, group_by_title = excluded.group_by_title,
			utc_offset = excluded.utc_offset`,
		userID, p.QuietOn, p.QuietFrom, p.QuietTo, p.NotDuringFilm, p.GroupByTitle, p.UTCOffset); err != nil {
		return fmt.Errorf("notify: save settings of user %d: %w", userID, err)
	}
	return nil
}

// Groups rend tous les groupes avec leurs membres, celui par défaut d'abord.
// everyone : tous les comptes, pour rendre au groupe par défaut ceux qui n'ont
// de ligne nulle part.
func (s Store) Groups(everyone []int) ([]Group, error) {
	rows, err := s.DB().Query(`SELECT ` + groupColumns + ` FROM notification_groups g ORDER BY g.is_default DESC, g.id`)
	if err != nil {
		return nil, fmt.Errorf("notify: list groups: %w", err)
	}
	groups := []Group{}
	for rows.Next() {
		group, err := scanGroup(rows)
		if err != nil {
			rows.Close()
			return nil, fmt.Errorf("notify: scan group: %w", err)
		}
		groups = append(groups, group)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("notify: list groups: %w", err)
	}
	of, err := s.memberships()
	if err != nil {
		return nil, err
	}
	for _, userID := range everyone {
		groupID, placed := of[userID]
		for i := range groups {
			if groups[i].ID == groupID || (!placed && groups[i].IsDefault) {
				groups[i].Members = append(groups[i].Members, userID)
				break
			}
		}
	}
	return groups, nil
}

func (s Store) memberships() (map[int]int, error) {
	rows, err := s.DB().Query(`SELECT user_id, group_id FROM notification_members`)
	if err != nil {
		return nil, fmt.Errorf("notify: list members: %w", err)
	}
	defer rows.Close()
	out := map[int]int{}
	for rows.Next() {
		var userID, groupID int
		if err := rows.Scan(&userID, &groupID); err != nil {
			return nil, fmt.Errorf("notify: scan member: %w", err)
		}
		out[userID] = groupID
	}
	return out, rows.Err()
}

// maxGroupName borne le nom d'un groupe.
const maxGroupName = 40

// SaveGroup crée (ID 0) ou modifie un groupe, et y met les comptes de
// g.Members. Un compte retiré de la liste revient au groupe par défaut. Rend
// le numéro du groupe.
func (s Store) SaveGroup(g Group) (int, error) {
	g.Name = strings.TrimSpace(g.Name)
	if len([]rune(g.Name)) > maxGroupName {
		return 0, ErrInvalid
	}
	raw, err := json.Marshal(g.Kinds.known())
	if err != nil {
		return 0, fmt.Errorf("notify: encode group kinds: %w", err)
	}
	tx, err := s.DB().Begin()
	if err != nil {
		return 0, fmt.Errorf("notify: save group: %w", err)
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validé

	var defaultID int
	if err := tx.QueryRow(`SELECT id FROM notification_groups WHERE is_default = 1`).Scan(&defaultID); err != nil {
		return 0, fmt.Errorf("notify: default group: %w", err)
	}
	// Seul le groupe créé avec le serveur peut ne pas avoir de nom.
	if g.Name == "" && (g.ID == 0 || g.ID != defaultID) {
		return 0, ErrInvalid
	}
	if g.ID == 0 {
		result, err := tx.Exec(`INSERT INTO notification_groups (name, kinds, is_default, name_server) VALUES (?, ?, 0, COALESCE(?, 0))`,
			g.Name, string(raw), g.NameServer)
		if err != nil {
			return 0, fmt.Errorf("notify: create group: %w", err)
		}
		id, err := result.LastInsertId()
		if err != nil {
			return 0, fmt.Errorf("notify: group id: %w", err)
		}
		g.ID = int(id)
	} else {
		result, err := tx.Exec(`UPDATE notification_groups SET name = ?, kinds = json_patch(kinds, ?),
				name_server = COALESCE(?, name_server) WHERE id = ?`,
			g.Name, string(raw), g.NameServer, g.ID)
		if err != nil {
			return 0, fmt.Errorf("notify: update group %d: %w", g.ID, err)
		}
		if n, err := result.RowsAffected(); err != nil || n == 0 {
			return 0, errors.Join(ErrNotFound, err)
		}
	}
	// Les membres d'abord : changer de groupe par défaut fige ensuite ceux qui
	// n'avaient pas de ligne là où ils étaient. Seuls les nouveaux comptes
	// doivent suivre le changement.
	if _, err := tx.Exec(`DELETE FROM notification_members WHERE group_id = ?`, g.ID); err != nil {
		return 0, fmt.Errorf("notify: clear members: %w", err)
	}
	for _, userID := range g.Members {
		if _, err := tx.Exec(`INSERT INTO notification_members (user_id, group_id)
			SELECT id, ? FROM users WHERE id = ? ON CONFLICT (user_id) DO UPDATE SET group_id = excluded.group_id`,
			g.ID, userID); err != nil {
			return 0, fmt.Errorf("notify: add member %d: %w", userID, err)
		}
	}
	if g.IsDefault && g.ID != defaultID {
		if _, err := tx.Exec(`INSERT INTO notification_members (user_id, group_id)
			SELECT id, ? FROM users WHERE id NOT IN (SELECT user_id FROM notification_members)`, defaultID); err != nil {
			return 0, fmt.Errorf("notify: settle members: %w", err)
		}
		if _, err := tx.Exec(`UPDATE notification_groups SET is_default = (id = ?)`, g.ID); err != nil {
			return 0, fmt.Errorf("notify: change default group: %w", err)
		}
	}
	if err := tx.Commit(); err != nil {
		return 0, fmt.Errorf("notify: save group: %w", err)
	}
	return g.ID, nil
}

// DeleteGroup supprime un groupe ; ses membres reviennent à celui par défaut.
func (s Store) DeleteGroup(id int) error {
	var isDefault bool
	err := s.DB().QueryRow(`SELECT is_default FROM notification_groups WHERE id = ?`, id).Scan(&isDefault)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return ErrNotFound
	case err != nil:
		return fmt.Errorf("notify: find group %d: %w", id, err)
	case isDefault:
		return ErrDefaultGroup
	}
	if _, err := s.DB().Exec(`DELETE FROM notification_groups WHERE id = ?`, id); err != nil {
		return fmt.Errorf("notify: delete group %d: %w", id, err)
	}
	return nil
}

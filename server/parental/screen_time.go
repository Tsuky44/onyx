package parental

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"project-player/server/database"
)

// Le temps d'écran d'un profil enfant (ADR
// 2026-12-18-fytroz-la-page-de-l-enfant) : une durée par jour, une durée par
// semaine et une heure de coucher, que ses parents choisissent.
//
// Le temps regardé vient de playback_history, qui le compte déjà sans les
// pauses ni les chargements : un second compteur finirait par dire autre chose
// que l'historique affiché au même endroit.
//
// Les jours sont ceux du serveur (TZ) : l'horloge de l'appareil est dans les
// mains de l'enfant.

// dayStartHour est l'heure où une journée commence : le coucher dure jusque-là,
// et un film fini à 0 h 20 compte pour la soirée, pas pour le lendemain.
const dayStartHour = 6

// Ce qui arrête la lecture (ScreenTime.Over).
const (
	OverDay     = "day"
	OverWeek    = "week"
	OverBedtime = "bedtime"
)

// ErrBadRules : des durées ou une heure qui ne se règlent pas.
var ErrBadRules = errors.New("parental: invalid screen time rules")

// DayRule est la règle d'un jour de la semaine.
type DayRule struct {
	// Minutes est la durée du jour : nil sans limite, 0 pour un jour sans
	// écran.
	Minutes *int `json:"minutes"`
	// Bedtime est l'heure du coucher, « 20:30 » ; vide sans coucher. Avant six
	// heures, c'est celle de la nuit qui suit.
	Bedtime string `json:"bedtime"`
}

// ScreenRules est ce que les parents ont choisi.
type ScreenRules struct {
	// WeekMinutes est la durée du lundi au dimanche, nil sans limite. Elle
	// s'ajoute à celle du jour : la première atteinte arrête la lecture.
	WeekMinutes *int `json:"week_minutes"`
	// Days va du lundi au dimanche.
	Days []DayRule `json:"days"`
}

func (r ScreenRules) validate() error {
	if len(r.Days) != 7 || (r.WeekMinutes != nil && (*r.WeekMinutes < 1 || *r.WeekMinutes > 7*24*60)) {
		return ErrBadRules
	}
	for _, day := range r.Days {
		if day.Minutes != nil && (*day.Minutes < 0 || *day.Minutes > 24*60) {
			return ErrBadRules
		}
		if day.Bedtime == "" {
			continue
		}
		// Au début de la journée, le coucher fermerait tout le jour : c'est un
		// jour sans écran, qui se dit par sa durée.
		if at, err := time.Parse("15:04", day.Bedtime); err != nil || (at.Hour() == dayStartHour && at.Minute() == 0) {
			return ErrBadRules
		}
	}
	return nil
}

// ScreenTime est où en est l'enfant.
type ScreenTime struct {
	Rules ScreenRules `json:"rules"`
	// Over dit ce qui arrête la lecture : OverDay, OverWeek, OverBedtime, ou
	// vide quand l'enfant peut regarder.
	Over string `json:"over"`
	// RemainingSeconds est ce qu'il peut encore regarder d'affilée, nil quand
	// rien ne l'arrêtera aujourd'hui.
	RemainingSeconds    *int `json:"remaining_seconds"`
	WatchedTodaySeconds int  `json:"watched_today_seconds"`
	WatchedWeekSeconds  int  `json:"watched_week_seconds"`
	// Today est la règle du jour en cours.
	Today DayRule `json:"today"`
	// FreeUntil : un parent a accordé du temps jusque-là, quoi que disent les
	// règles.
	FreeUntil *time.Time `json:"free_until,omitempty"`
	// ResumesAt : quand la lecture sera de nouveau possible, une fois arrêtée.
	// Absent quand aucun jour n'a d'écran.
	ResumesAt *time.Time `json:"resumes_at,omitempty"`
	// ServerTime est l'heure d'ici, « 21:58 ». L'app la compare à la sienne :
	// un conteneur sans TZ coucherait l'enfant avec deux heures de retard.
	ServerTime string `json:"server_time"`
}

// dayStart est le début de la journée en cours.
func dayStart(now time.Time) time.Time {
	y, m, d := now.Date()
	if now.Hour() < dayStartHour {
		d--
	}
	return time.Date(y, m, d, dayStartHour, 0, 0, 0, now.Location())
}

// weekday compte du lundi (0) au dimanche (6).
func weekday(day time.Time) int { return (int(day.Weekday()) + 6) % 7 }

func weekStart(day time.Time) time.Time { return day.AddDate(0, 0, -weekday(day)) }

// bedtimeOf est l'instant du coucher de la journée commencée à day.
func bedtimeOf(day time.Time, rule DayRule) (time.Time, bool) {
	at, err := time.Parse("15:04", rule.Bedtime)
	if err != nil {
		return time.Time{}, false
	}
	y, m, d := day.Date()
	if at.Hour() < dayStartHour {
		d++
	}
	return time.Date(y, m, d, at.Hour(), at.Minute(), 0, 0, day.Location()), true
}

// at dit où en est un enfant qui a déjà regardé today et week.
func (r ScreenRules) at(now time.Time, today, week time.Duration, freeUntil time.Time) ScreenTime {
	start := dayStart(now)
	rule := r.Days[weekday(start)]
	out := ScreenTime{
		Rules: r, Today: rule, ServerTime: now.Format("15:04"),
		WatchedTodaySeconds: int(today / time.Second), WatchedWeekSeconds: int(week / time.Second),
	}

	left, limited := time.Duration(0), false
	stop := func(reason string, rest time.Duration) {
		if rest <= 0 && out.Over == "" {
			out.Over = reason
		}
		if !limited || rest < left {
			left, limited = rest, true
		}
	}
	// La semaine d'abord : c'est elle qui ferme le plus longtemps, donc elle
	// qu'il faut annoncer.
	if r.WeekMinutes != nil {
		stop(OverWeek, time.Duration(*r.WeekMinutes)*time.Minute-week)
	}
	if rule.Minutes != nil {
		stop(OverDay, time.Duration(*rule.Minutes)*time.Minute-today)
	}
	if bedtime, ok := bedtimeOf(start, rule); ok {
		stop(OverBedtime, bedtime.Sub(now))
	}

	if free := freeUntil.Sub(now); free > 0 {
		until := freeUntil.UTC()
		out.FreeUntil = &until
		out.Over = ""
		left = max(left, free)
	}
	if !limited {
		return out
	}
	seconds := max(0, int(left/time.Second))
	out.RemainingSeconds = &seconds
	if out.Over != "" {
		out.ResumesAt = r.nextOpening(start, out.Over == OverWeek)
	}
	return out
}

// nextOpening est le prochain matin où il y a de l'écran : une semaine épuisée
// attend le lundi, et un jour à zéro se saute.
func (r ScreenRules) nextOpening(start time.Time, weekOver bool) *time.Time {
	day := start.AddDate(0, 0, 1)
	if weekOver {
		day = weekStart(start).AddDate(0, 0, 7)
	}
	for range 7 {
		if minutes := r.Days[weekday(day)].Minutes; minutes == nil || *minutes > 0 {
			opening := day.UTC()
			return &opening
		}
		day = day.AddDate(0, 0, 1)
	}
	return nil
}

// ScreenTimeOf lit où en est un compte. Un compte ordinaire, ou un enfant sans
// règle, n'est jamais arrêté.
func ScreenTimeOf(userID int, now time.Time) (ScreenTime, error) {
	var raw string
	var freeUntil int64
	err := database.DB.QueryRow(`
		SELECT COALESCE(s.rules, ''), COALESCE(s.free_until, 0)
		FROM users u LEFT JOIN child_screen_time s ON s.child_id = u.id AND u.child_max_age > 0
		WHERE u.id = ?`, userID).Scan(&raw, &freeUntil)
	if errors.Is(err, sql.ErrNoRows) {
		return ScreenTime{}, ErrNotFound
	}
	if err != nil {
		return ScreenTime{}, fmt.Errorf("load screen time of %d: %w", userID, err)
	}
	rules, err := decodeRules(raw)
	if err != nil {
		return ScreenTime{}, fmt.Errorf("screen time of %d: %w", userID, err)
	}
	start := dayStart(now)
	today, err := watchedSince(userID, start)
	if err != nil {
		return ScreenTime{}, err
	}
	week, err := watchedSince(userID, weekStart(start))
	if err != nil {
		return ScreenTime{}, err
	}
	return rules.at(now, today, week, time.Unix(freeUntil, 0)), nil
}

func decodeRules(raw string) (ScreenRules, error) {
	rules := ScreenRules{Days: make([]DayRule, 7)}
	if raw == "" || raw == "{}" {
		return rules, nil
	}
	if err := json.Unmarshal([]byte(raw), &rules); err != nil {
		return ScreenRules{}, err
	}
	return rules, rules.validate()
}

// watchedSince est le temps regardé depuis cet instant. Une lecture commencée
// avant n'y compte pas pour plus que ce qui s'est écoulé depuis.
func watchedSince(userID int, since time.Time) (time.Duration, error) {
	var seconds int64
	err := database.DB.QueryRow(`
		SELECT COALESCE(SUM(MIN(watched_seconds, CAST(strftime('%s', ended_at) AS INTEGER) - ?2)), 0)
		FROM playback_history WHERE user_id = ?1 AND ended_at > ?3`,
		userID, since.Unix(), since.UTC().Format(time.DateTime)).Scan(&seconds)
	if err != nil {
		return 0, fmt.Errorf("sum watch time of %d: %w", userID, err)
	}
	return time.Duration(seconds) * time.Second, nil
}

// SetScreenRules remplace les règles d'un enfant.
func SetScreenRules(guardianID, childID int, rules ScreenRules) error {
	if err := RequireGuardian(guardianID, childID); err != nil {
		return err
	}
	if err := rules.validate(); err != nil {
		return err
	}
	raw, err := json.Marshal(rules)
	if err != nil {
		return fmt.Errorf("encode screen time of child %d: %w", childID, err)
	}
	if _, err := database.DB.Exec(`
		INSERT INTO child_screen_time (child_id, rules) VALUES (?, ?)
		ON CONFLICT (child_id) DO UPDATE SET rules = excluded.rules`, childID, string(raw)); err != nil {
		return fmt.Errorf("set screen time of child %d: %w", childID, err)
	}
	return nil
}

// maxGiven borne ce qu'un parent accorde en une fois : au-delà, c'est une règle
// à changer.
const maxGiven = 4 * time.Hour

// GiveTime laisse l'enfant regarder encore ce temps-là, quoi que disent les
// règles ; redonné, il s'ajoute. Zéro reprend ce qui était accordé. C'est une
// heure de fin et non une rallonge de la durée du jour : après le coucher, une
// rallonge n'ouvrirait rien.
func GiveTime(guardianID, childID int, given time.Duration, now time.Time) error {
	if err := RequireGuardian(guardianID, childID); err != nil {
		return err
	}
	if given < 0 || given > maxGiven {
		return ErrBadRules
	}
	if _, err := database.DB.Exec(`
		INSERT INTO child_screen_time (child_id, free_until) VALUES (?1, ?2 + ?3)
		ON CONFLICT (child_id) DO UPDATE SET
			free_until = CASE WHEN ?3 = 0 THEN 0 ELSE MAX(free_until, ?2) + ?3 END`,
		childID, now.Unix(), int64(given/time.Second)); err != nil {
		return fmt.Errorf("give time to child %d: %w", childID, err)
	}
	return nil
}

// ChildrenOutOfTime rend les enfants que leurs règles arrêtent à cet instant.
func ChildrenOutOfTime(now time.Time) ([]int, error) {
	rows, err := database.DB.Query(`
		SELECT s.child_id FROM child_screen_time s
		JOIN users u ON u.id = s.child_id AND u.child_max_age > 0`)
	if err != nil {
		return nil, fmt.Errorf("list children with screen time: %w", err)
	}
	// Lus d'un bloc avant d'interroger chacun : la base n'a que quelques
	// connexions, et un curseur ouvert en garderait une.
	var ids []int
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, fmt.Errorf("scan child with screen time: %w", err)
		}
		ids = append(ids, id)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list children with screen time: %w", err)
	}
	var over []int
	for _, id := range ids {
		status, err := ScreenTimeOf(id, now)
		if err != nil {
			return nil, err
		}
		if status.Over != "" {
			over = append(over, id)
		}
	}
	return over, nil
}

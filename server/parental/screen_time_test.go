package parental

import (
	"errors"
	"testing"
	"time"

	"project-player/server/database"
)

// everyDay pose la même règle sur les sept jours.
func everyDay(rule DayRule) []DayRule {
	days := make([]DayRule, 7)
	for i := range days {
		days[i] = rule
	}
	return days
}

func minutes(n int) *int { return &n }

func TestWhatStopsAChild(t *testing.T) {
	paris, err := time.LoadLocation("Europe/Paris")
	if err != nil {
		t.Skipf("fuseaux absents : %v", err)
	}
	// Le 2026-12-18 est un vendredi.
	at := func(day, hour, minute int) time.Time { return time.Date(2026, 12, day, hour, minute, 0, 0, paris) }
	schoolNight := everyDay(DayRule{Minutes: minutes(90), Bedtime: "20:30"})
	noMonday := everyDay(DayRule{Minutes: minutes(60)})
	noMonday[0] = DayRule{Minutes: minutes(0)}
	lateFriday := everyDay(DayRule{Bedtime: "20:30"})
	lateFriday[4] = DayRule{Bedtime: "00:30"}

	for _, tt := range []struct {
		name        string
		rules       ScreenRules
		now         time.Time
		today, week int // minutes
		free        time.Time
		over        string
		left        int // minutes, -1 sans limite
		resumes     time.Time
	}{
		{name: "sans règle, rien n'arrête", rules: ScreenRules{Days: make([]DayRule, 7)}, now: at(18, 23, 0), today: 600, left: -1},
		{name: "il reste de la durée du jour", rules: ScreenRules{Days: schoolNight}, now: at(18, 17, 0), today: 48, left: 42},
		{name: "le coucher vient avant la fin de la durée", rules: ScreenRules{Days: schoolNight}, now: at(18, 20, 20), today: 10, left: 10},
		{name: "la durée du jour est épuisée", rules: ScreenRules{Days: schoolNight}, now: at(18, 17, 0), today: 90, over: OverDay, resumes: at(19, 6, 0)},
		{name: "après le coucher", rules: ScreenRules{Days: schoolNight}, now: at(18, 21, 0), over: OverBedtime, resumes: at(19, 6, 0)},
		{name: "la nuit appartient encore à la veille", rules: ScreenRules{Days: schoolNight}, now: at(19, 2, 0), over: OverBedtime, resumes: at(19, 6, 0)},
		{name: "à six heures, une journée neuve", rules: ScreenRules{Days: schoolNight}, now: at(19, 6, 0), left: 90},
		{name: "un coucher après minuit", rules: ScreenRules{Days: lateFriday}, now: at(19, 0, 15), left: 15},
		{name: "la semaine s'ajoute au jour", rules: ScreenRules{WeekMinutes: minutes(300), Days: schoolNight}, now: at(18, 17, 0), today: 10, week: 280, left: 20},
		{name: "une semaine épuisée attend le lundi", rules: ScreenRules{WeekMinutes: minutes(300), Days: schoolNight}, now: at(18, 21, 0), week: 300, over: OverWeek, resumes: at(21, 6, 0)},
		{name: "et un lundi sans écran se saute", rules: ScreenRules{WeekMinutes: minutes(300), Days: noMonday}, now: at(18, 17, 0), week: 301, over: OverWeek, resumes: at(22, 6, 0)},
		{name: "un jour sans écran", rules: ScreenRules{Days: noMonday}, now: at(21, 10, 0), over: OverDay, resumes: at(22, 6, 0)},
		{name: "aucun jour n'a d'écran", rules: ScreenRules{Days: everyDay(DayRule{Minutes: minutes(0)})}, now: at(18, 10, 0), over: OverDay},
		{name: "du temps accordé ouvre après le coucher", rules: ScreenRules{Days: schoolNight}, now: at(18, 21, 0), today: 90, free: at(18, 21, 30), left: 30},
		{name: "du temps accordé ne raccourcit pas la journée", rules: ScreenRules{Days: schoolNight}, now: at(18, 17, 0), free: at(18, 17, 30), left: 90},
		{name: "du temps accordé passé ne vaut plus rien", rules: ScreenRules{Days: schoolNight}, now: at(18, 21, 30), free: at(18, 21, 30), over: OverBedtime, resumes: at(19, 6, 0)},
	} {
		if err := tt.rules.validate(); err != nil {
			t.Fatalf("%s : %v", tt.name, err)
		}
		got := tt.rules.at(tt.now, time.Duration(tt.today)*time.Minute, time.Duration(tt.week)*time.Minute, tt.free)
		if got.Over != tt.over {
			t.Errorf("%s : arrêté par %q, attendu %q", tt.name, got.Over, tt.over)
		}
		left := -1
		if got.RemainingSeconds != nil {
			left = *got.RemainingSeconds / 60
		}
		if left != tt.left {
			t.Errorf("%s : reste %d min, attendu %d", tt.name, left, tt.left)
		}
		if (got.ResumesAt == nil) != tt.resumes.IsZero() || (got.ResumesAt != nil && !got.ResumesAt.Equal(tt.resumes)) {
			t.Errorf("%s : reprend %v, attendu %v", tt.name, got.ResumesAt, tt.resumes)
		}
	}
}

func TestTheDayStartsAtSixEvenWhenTheClocksChange(t *testing.T) {
	paris, err := time.LoadLocation("Europe/Paris")
	if err != nil {
		t.Skipf("fuseaux absents : %v", err)
	}
	for _, day := range []int{28, 29} { // passage à l'heure d'été, le 2026-03-29
		now := time.Date(2026, 3, day, 6, 30, 0, 0, paris)
		if got, want := dayStart(now), time.Date(2026, 3, day, 6, 0, 0, 0, paris); !got.Equal(want) {
			t.Errorf("dayStart(%v) = %v", now, got)
		}
	}
}

func TestRulesThatCannotBeSet(t *testing.T) {
	for name, rules := range map[string]ScreenRules{
		"six jours":             {Days: make([]DayRule, 6)},
		"une semaine à zéro":    {WeekMinutes: minutes(0), Days: make([]DayRule, 7)},
		"une durée négative":    {Days: everyDay(DayRule{Minutes: minutes(-1)})},
		"plus d'un jour":        {Days: everyDay(DayRule{Minutes: minutes(1441)})},
		"une heure illisible":   {Days: everyDay(DayRule{Bedtime: "25:00"})},
		"un coucher au matin":   {Days: everyDay(DayRule{Bedtime: "06:00"})},
		"une heure sans minute": {Days: everyDay(DayRule{Bedtime: "20"})},
	} {
		if err := rules.validate(); !errors.Is(err, ErrBadRules) {
			t.Errorf("%s : %v", name, err)
		}
	}
}

// Le temps vient de l'historique de lecture, et les règles ne valent que pour
// un profil enfant, posées par un de ses parents.
func TestTheWatchTimeOfAChildIsCountedFromTheirHistory(t *testing.T) {
	seedFamily(t)
	now := time.Date(2026, 12, 18, 17, 0, 0, 0, time.UTC) // un vendredi
	watch := func(userID int, ended time.Time, watched time.Duration) {
		t.Helper()
		if _, err := database.DB.Exec(`
			INSERT INTO playback_history (user_id, media_id, media_type, title, started_at, ended_at, watched_seconds)
			VALUES (?, 10, 'movie', 'Totoro', ?, ?, ?)`, userID,
			ended.Add(-watched).Format(time.DateTime), ended.Format(time.DateTime), int(watched/time.Second)); err != nil {
			t.Fatal(err)
		}
	}
	watch(2, now.Add(-time.Hour), 40*time.Minute)
	watch(2, now, 20*time.Minute)
	watch(2, time.Date(2026, 12, 18, 6, 10, 0, 0, time.UTC), 2*time.Hour) // à cheval sur six heures : dix minutes
	watch(2, time.Date(2026, 12, 14, 18, 0, 0, 0, time.UTC), time.Hour)   // lundi
	watch(2, time.Date(2026, 12, 13, 18, 0, 0, 0, time.UTC), time.Hour)   // la semaine d'avant
	watch(1, now, 3*time.Hour)

	status := func(userID int) ScreenTime {
		t.Helper()
		got, err := ScreenTimeOf(userID, now)
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	rules := ScreenRules{Days: everyDay(DayRule{Minutes: minutes(60)})}
	if err := SetScreenRules(4, 2, rules); !errors.Is(err, ErrNotGuardian) {
		t.Errorf("des règles posées par un tiers : %v", err)
	}
	if err := SetScreenRules(1, 2, ScreenRules{}); !errors.Is(err, ErrBadRules) {
		t.Errorf("des règles sans jours : %v", err)
	}
	// Aujourd'hui : 40 + 20 + 10 minutes. La semaine prend les deux heures
	// entières, et lundi.
	got := status(2)
	if got.Over != "" || got.RemainingSeconds != nil || got.WatchedTodaySeconds != 70*60 || got.WatchedWeekSeconds != (60+120+60)*60 {
		t.Errorf("avant les règles : %+v", got)
	}

	if err := SetScreenRules(1, 2, rules); err != nil {
		t.Fatal(err)
	}
	if got := status(2); got.Over != OverDay || *got.RemainingSeconds != 0 {
		t.Errorf("une heure par jour, 70 minutes vues : %+v", got)
	}
	if over, err := ChildrenOutOfTime(now); err != nil || len(over) != 1 || over[0] != 2 {
		t.Errorf("ChildrenOutOfTime = %v, %v", over, err)
	}

	for _, given := range []time.Duration{30 * time.Minute, 30 * time.Minute} {
		if err := GiveTime(1, 2, given, now); err != nil {
			t.Fatal(err)
		}
	}
	if got := status(2); got.Over != "" || *got.RemainingSeconds != 3600 || got.FreeUntil == nil || !got.FreeUntil.Equal(now.Add(time.Hour)) {
		t.Errorf("deux fois trente minutes accordées : %+v", got)
	}
	if err := GiveTime(1, 2, 0, now); err != nil {
		t.Fatal(err)
	}
	if got := status(2); got.Over != OverDay || got.FreeUntil != nil {
		t.Errorf("le temps accordé est repris : %+v", got)
	}
	if err := GiveTime(4, 2, time.Minute, now); !errors.Is(err, ErrNotGuardian) {
		t.Errorf("du temps donné par un tiers : %v", err)
	}
	if err := GiveTime(1, 2, 5*time.Hour, now); !errors.Is(err, ErrBadRules) {
		t.Errorf("cinq heures d'un coup : %v", err)
	}

	// Du temps donné à un enfant sans règle ne les invente pas.
	if err := SetGuardians(3, []int{1}); err != nil {
		t.Fatal(err)
	}
	if err := GiveTime(1, 3, time.Minute, now); err != nil {
		t.Fatal(err)
	}
	if got := status(3); got.Over != "" || got.RemainingSeconds != nil {
		t.Errorf("sans règle : %+v", got)
	}

	// Redevenu un compte ordinaire, plus rien ne l'arrête.
	if _, err := database.DB.Exec(`UPDATE users SET child_max_age = 0 WHERE id = 2`); err != nil {
		t.Fatal(err)
	}
	if got := status(2); got.Over != "" || got.RemainingSeconds != nil {
		t.Errorf("un compte ordinaire : %+v", got)
	}
	if over, err := ChildrenOutOfTime(now); err != nil || len(over) != 0 {
		t.Errorf("ChildrenOutOfTime = %v, %v", over, err)
	}
}

func TestTheMarksOfAChildNameTheTitlesOnTheServer(t *testing.T) {
	seedFamily(t)
	for _, step := range []struct {
		change func(guardianID, childID, mediaID int) error
		media  int
	}{{AddTitle, 11}, {AddTitle, 13}, {HideTitle, 22}} {
		if err := step.change(1, 2, step.media); err != nil {
			t.Fatal(err)
		}
	}
	marks, err := MarksOf(2)
	if err != nil || len(marks) != 3 {
		t.Fatalf("MarksOf = %+v, %v", marks, err)
	}
	// Le dernier choix d'abord ; le film en deux versions n'y est qu'une fois.
	for i, want := range []struct {
		media  int
		hidden bool
	}{{20, true}, {13, false}, {11, false}} {
		if marks[i].MediaID != want.media || marks[i].Hidden != want.hidden || marks[i].By != "parent" || time.Since(marks[i].At) > time.Minute {
			t.Errorf("choix %d = %+v, attendu %+v", i, marks[i], want)
		}
	}
	if marks[2].Age == nil || *marks[2].Age != 16 || marks[1].Age != nil {
		t.Errorf("âges = %+v", marks)
	}
	if _, err := database.DB.Exec(`DELETE FROM medias WHERE id IN (11, 14)`); err != nil {
		t.Fatal(err)
	}
	if marks, err := MarksOf(2); err != nil || len(marks) != 2 {
		t.Errorf("un titre parti du serveur ne se liste plus : %+v, %v", marks, err)
	}
}

package presence

import (
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/database/dbtest"
)

type fixture struct {
	*testing.T
	clock time.Time
	store *Store
}

func setup(t *testing.T) *fixture {
	t.Helper()
	dbtest.Open(t)
	fx := &fixture{T: t, clock: time.Date(2027, 1, 2, 20, 0, 0, 0, time.UTC)}
	for id, name := range map[int]string{1: "owner", 2: "lea"} {
		if _, err := database.DB.Exec(
			`INSERT INTO users (id, username, password_hash) VALUES (?, ?, 'x')`, id, name); err != nil {
			t.Fatalf("insert user: %v", err)
		}
	}
	fx.restart()
	return fx
}

// restart repart d'un registre vide, comme un serveur relancé.
func (fx *fixture) restart()                { fx.store = New(func() time.Time { return fx.clock }) }
func (fx *fixture) advance(d time.Duration) { fx.clock = fx.clock.Add(d) }

func app(token byte, userID int) App {
	return App{Key: [32]byte{token}, UserID: userID, Device: "Salon", Client: "Android TV 1.4", Local: true}
}

func (fx *fixture) visits() []Visit {
	fx.Helper()
	visits, err := Visits(50, 0, 0)
	if err != nil {
		fx.Fatal(err)
	}
	return visits
}

func (fx *fixture) online(want int) []Online {
	fx.Helper()
	online := fx.store.Online()
	if len(online) != want {
		fx.Fatalf("en ligne = %+v, want %d", online, want)
	}
	return online
}

// stay garde l'app ouverte, au rythme de son attente.
func (fx *fixture) stay(a App, d time.Duration) {
	for end := fx.clock.Add(d); fx.clock.Before(end); {
		fx.advance(20 * time.Second)
		fx.store.Seen(a)
		fx.store.Sweep()
	}
}

func TestAnOpenAppIsOnlineUntilItsSilence(t *testing.T) {
	fx := setup(t)
	tv := app(1, 2)
	opened := fx.clock
	fx.store.Seen(tv)
	fx.stay(tv, 10*time.Minute)
	if got := fx.online(1)[0]; !got.Since.Equal(opened) || got.Device != "Salon" {
		t.Fatalf("en ligne = %+v, want since %v", got, opened)
	}
	closed := fx.clock

	fx.advance(StaleAfter - time.Second)
	fx.store.Sweep()
	fx.online(1)
	fx.advance(time.Second)
	fx.store.Sweep()
	fx.online(0)

	visits := fx.visits()
	if len(visits) != 1 {
		t.Fatalf("visites = %+v, want 1", visits)
	}
	// La fin de la visite est la dernière trace, pas le moment où le silence
	// s'est constaté.
	if got := visits[0]; !got.StartedAt.Equal(opened) || !got.LastSeenAt.Equal(closed) || got.Username != "lea" {
		t.Fatalf("visite = %+v, want %v -> %v", got, opened, closed)
	}
}

// Une app qui coupe son attente et la reprend (changement de compte, de réseau)
// n'est pas partie ; celle qui ne la reprend pas l'est vite.
func TestACutWaitLeavesSoonerThanASilence(t *testing.T) {
	fx := setup(t)
	phone := app(1, 2)
	fx.store.Seen(phone)
	fx.store.Left(phone.Key)
	fx.advance(2 * time.Second)
	fx.store.Seen(phone)
	fx.advance(leaveGrace + time.Second)
	fx.store.Sweep()
	fx.online(1)

	fx.store.Left(phone.Key)
	fx.advance(leaveGrace)
	fx.store.Sweep()
	fx.online(0)
}

func TestReopeningSoonContinuesTheVisit(t *testing.T) {
	fx := setup(t)
	phone := app(1, 2)
	opened := fx.clock
	fx.store.Seen(phone)
	fx.advance(StaleAfter)
	fx.store.Sweep()
	fx.advance(2 * time.Minute)
	fx.store.Seen(phone)
	if got := fx.online(1)[0]; !got.Since.Equal(opened) {
		t.Fatalf("depuis = %v, want %v", got.Since, opened)
	}
	fx.advance(StaleAfter)
	fx.store.Sweep()
	fx.advance(resumeWindow)
	fx.store.Seen(phone)
	if visits := fx.visits(); len(visits) != 2 || !visits[0].StartedAt.Equal(fx.clock) {
		t.Fatalf("visites = %+v, want a second one", visits)
	}
}

// Un redémarrage du serveur n'est pas une connexion de tout le monde.
func TestARestartKeepsTheVisit(t *testing.T) {
	fx := setup(t)
	tv := app(1, 2)
	opened := fx.clock
	fx.store.Seen(tv)
	fx.stay(tv, time.Hour)
	fx.restart()
	fx.advance(time.Minute)
	fx.store.Seen(tv)
	if got := fx.online(1)[0]; !got.Since.Equal(opened) {
		t.Fatalf("depuis = %v, want %v", got.Since, opened)
	}
	if visits := fx.visits(); len(visits) != 1 {
		t.Fatalf("visites = %+v, want 1", visits)
	}
}

// Un écran en attente n'apprend que les arrivées et les départs.
func TestOnlyArrivalsAndDeparturesWakeTheScreen(t *testing.T) {
	fx := setup(t)
	tv, phone := app(1, 2), app(2, 1)
	woken := func(what string, want bool, act func()) {
		t.Helper()
		before, changed := fx.store.Revision(), fx.store.Changed()
		act()
		got := false
		select {
		case <-changed:
			got = true
		default:
		}
		if got != want || (fx.store.Revision() != before) != want {
			t.Errorf("%s : réveil = %v, want %v", what, got, want)
		}
	}
	woken("une arrivée", true, func() { fx.store.Seen(tv) })
	woken("une attente reprise", false, func() { fx.advance(20 * time.Second); fx.store.Seen(tv); fx.store.Sweep() })
	woken("un deuxième appareil", true, func() { fx.store.Seen(phone) })
	if online := fx.online(2); online[0].UserID != 1 {
		t.Errorf("la dernière arrivée n'est pas la première : %+v", online)
	}
	woken("une déconnexion", true, func() { fx.store.Drop(phone.Key) })
	woken("une session inconnue", false, func() { fx.store.Drop(phone.Key) })
	woken("un départ", true, func() { fx.advance(StaleAfter); fx.store.Sweep() })
}

// « Nouvel appareil » est une session qui vient de s'ouvrir, pas un téléviseur
// connu qu'on rallume.
func TestANewSessionIsToldFromAKnownDevice(t *testing.T) {
	fx := setup(t)
	known, fresh := app(1, 2), app(2, 2)
	for a, created := range map[App]time.Time{known: fx.clock.AddDate(0, -2, 0), fresh: fx.clock.Add(-10 * time.Second)} {
		digest := make([]byte, 0, 64)
		for _, b := range a.Key {
			digest = append(digest, "0123456789abcdef"[b>>4], "0123456789abcdef"[b&15])
		}
		if _, err := database.DB.Exec(`INSERT INTO sessions (token, user_id, created_at) VALUES (?, 2, ?)`,
			string(digest), created.Format("2006-01-02 15:04:05")); err != nil {
			t.Fatalf("insert session: %v", err)
		}
	}
	fx.store.Seen(known)
	fx.store.Seen(fresh)
	if visits := fx.visits(); len(visits) != 2 || !visits[0].NewSession || visits[1].NewSession {
		t.Fatalf("visites = %+v, want only the second one new", visits)
	}
}

func TestVisitsFilterPageAndExpire(t *testing.T) {
	fx := setup(t)
	for i := byte(1); i <= 4; i++ {
		fx.store.Seen(app(i, int(i%2)+1))
		fx.advance(time.Minute)
	}
	all := fx.visits()
	if len(all) != 4 || all[0].ID < all[3].ID {
		t.Fatalf("visites = %+v, want 4, newest first", all)
	}
	if page, err := Visits(2, all[1].ID, 0); err != nil || len(page) != 2 || page[0].ID != all[2].ID {
		t.Fatalf("page = %+v, %v", page, err)
	}
	if of, err := Visits(50, 0, 2); err != nil || len(of) != 2 || of[0].UserID != 2 {
		t.Fatalf("visites de lea = %+v, %v", of, err)
	}
	purgeVisits(fx.clock.Add(keepVisits + time.Hour))
	if left := fx.visits(); len(left) != 0 {
		t.Fatalf("visites gardées = %+v", left)
	}
}

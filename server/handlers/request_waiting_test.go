package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/calendar"
	"project-player/server/mediahub"
)

// La raison d'attente d'une demande se précise de ce que TMDB dit des sorties
// du titre : la date, et ce qui manque encore.

func TestAMovieWaitsForTheReleaseThatLetsItBeDownloaded(t *testing.T) {
	const today = "2026-12-06"
	cases := []struct {
		name     string
		days     calendar.ReleaseDays
		expected string
		want     string
		day      string
	}{
		{"en salle, numérique annoncé", calendar.ReleaseDays{Theatrical: "2026-11-18", Digital: "2027-01-20"}, "",
			"Au cinéma depuis le 18 novembre, sortie numérique le 20 janvier 2027 : aucune release avant.", "2027-01-20"},
		{"pas encore en salle, numérique annoncé", calendar.ReleaseDays{Theatrical: "2026-12-16", Digital: "2027-02-01"}, "",
			"Sortie numérique le 1er février 2027 : aucune release avant.", "2027-02-01"},
		{"le Blu-ray avant le numérique", calendar.ReleaseDays{Theatrical: "2026-09-02", Digital: "2027-03-01", Physical: "2026-12-20"}, "",
			"Au cinéma depuis le 2 septembre, sortie en Blu-ray le 20 décembre : aucune release avant.", "2026-12-20"},
		{"sorti en numérique, rien trouvé", calendar.ReleaseDays{Theatrical: "2026-06-10", Digital: "2026-10-01"}, "",
			"Sortie numérique le 1er octobre, mais aucune release trouvée pour l'instant.", ""},
		{"pas encore en salle", calendar.ReleaseDays{Theatrical: "2026-12-16"}, "",
			"Sortie au cinéma le 16 décembre : aucune release avant.", "2026-12-16"},
		{"en salle, numérique pas annoncé", calendar.ReleaseDays{Theatrical: "2026-11-18"}, "",
			"Au cinéma depuis le 18 novembre, sortie numérique pas encore annoncée : aucune release pour l'instant.", ""},
		{"sorti depuis longtemps", calendar.ReleaseDays{Theatrical: "2004-12-03"}, "",
			"Sorti le 3 décembre 2004, mais aucune release trouvée pour l'instant.", ""},
		{"TMDB ne sait rien, le compagnon donne la date", calendar.ReleaseDays{}, "2027-01-20T00:00:00Z",
			"Sortie attendue le 20 janvier 2027 : aucune release avant.", "2027-01-20"},
		{"la date du compagnon complète la salle", calendar.ReleaseDays{Theatrical: "2026-11-18"}, "2027-01-20",
			"Au cinéma depuis le 18 novembre, sortie attendue le 20 janvier 2027 : aucune release avant.", "2027-01-20"},
		{"rien de connu", calendar.ReleaseDays{}, "", "", ""},
	}
	for _, c := range cases {
		got, day := movieWaitCause("fr", c.days, c.expected, today)
		if got != c.want {
			t.Errorf("%s :\n  %q\nattendu\n  %q", c.name, got, c.want)
		}
		// Le jour que montre l'étiquette « Sortie le … » est celui dont parle la raison.
		if day != c.day {
			t.Errorf("%s : jour %q, attendu %q", c.name, day, c.day)
		}
	}
	english, _ := movieWaitCause("en", calendar.ReleaseDays{Theatrical: "2026-11-18", Digital: "2027-01-20"}, "", today)
	if english != "In theaters since November 18, digital release on January 20, 2027: nothing to download before then." {
		t.Errorf("anglais : %q", english)
	}
}

func TestAShowWaitsForTheSeasonThatWasAsked(t *testing.T) {
	const today = "2026-12-06"
	episode := func(season, number int, day string) calendar.Episode {
		return calendar.Episode{Season: season, Number: number, AirDate: day}
	}
	airing := calendar.Show{Episodes: []calendar.Episode{
		episode(2, 9, "2026-05-01"), episode(2, 10, "2026-05-08"),
		episode(3, 1, "2026-11-29"), episode(3, 2, "2026-12-06"), episode(3, 3, "2026-12-13"), episode(3, 4, ""),
		episode(4, 1, "2027-09-01"),
	}}
	cases := []struct {
		name    string
		seasons []int
		want    string
		day     string
	}{
		{"saison en cours", []int{3}, "Saison 3 en cours de diffusion, épisode 3 le 13 décembre : aucune release trouvée pour l'instant.", "2026-12-13"},
		{"saison pas commencée", []int{4}, "La saison 4 commence le 1er septembre 2027 : aucune release avant.", "2027-09-01"},
		{"saison finie", []int{2}, "Saison 2 diffusée jusqu'au 8 mai, mais aucune release trouvée pour l'instant.", ""},
		{"saison hors du programme connu", []int{1}, "", ""},
		{"toute la série", nil, "Saison 3 en cours de diffusion, épisode 3 le 13 décembre : aucune release trouvée pour l'instant.", "2026-12-13"},
	}
	for _, c := range cases {
		got, day := showWaitCause("fr", airing, c.seasons, today)
		if got != c.want || day != c.day {
			t.Errorf("%s :\n  %q (%q)\nattendu\n  %q (%q)", c.name, got, day, c.want, c.day)
		}
	}
	upcoming := calendar.Show{Episodes: []calendar.Episode{episode(1, 1, "2027-01-10"), episode(2, 1, "2027-09-10")}}
	if got, day := showWaitCause("fr", upcoming, nil, today); got != "Diffusion à partir du 10 janvier 2027 : aucune release avant." || day != "2027-01-10" {
		t.Errorf("plusieurs saisons à venir : %q (%q)", got, day)
	}
}

func TestTheNextSearchIsSaidInPlainWords(t *testing.T) {
	now := time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC)
	at := func(d time.Duration) string { return now.Add(d).Format(time.RFC3339) }
	cases := map[string]string{
		at(42 * time.Minute):  "Prochaine recherche dans 42 min.",
		at(5 * time.Hour):     "Prochaine recherche dans 5 h.",
		at(72 * time.Hour):    "Prochaine recherche dans 3 j.",
		at(-10 * time.Minute): "Nouvelle recherche imminente.",
		"":                    "",
		"bientôt":             "",
	}
	for raw, want := range cases {
		if got := nextAttemptWords("fr", raw, now); got != want {
			t.Errorf("%q : %q, attendu %q", raw, got, want)
		}
	}
}

func TestOnlyAReasonTiedToTheReleaseIsRewritten(t *testing.T) {
	now := time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC)
	notSent := &mediahub.Waiting{Message: "Cette demande n’est pas encore partie au téléchargement."}
	if explainsWaiting(notSent, false) || explainsWaiting(nil, true) {
		t.Fatal("une demande pas encore partie, ou sans raison, ne se réécrit pas")
	}
	searched := &mediahub.Waiting{Message: "Release non disponible au téléchargement", NextAttemptAt: now.Add(42 * time.Minute).Format(time.RFC3339)}
	if !explainsWaiting(searched, false) {
		t.Fatal("une recherche sans résultat se précise")
	}
	// Sans rien de TMDB, la recherche se dit quand même, avec la suivante.
	plain := explainedWaiting("fr", searched, "", now)
	if plain.Message != "Aucune release trouvée pour l'instant. Prochaine recherche dans 42 min." || plain.NextAttemptAt != searched.NextAttemptAt {
		t.Errorf("sans cause : %+v", plain)
	}
	if searched.Message != "Release non disponible au téléchargement" {
		t.Error("la raison du compagnon ne doit pas être modifiée en place")
	}
	// Une sortie attendue sans date ni programme : la phrase du compagnon reste.
	unreleased := &mediahub.Waiting{Message: "Pas encore sorti, le téléchargement démarrera après sa sortie."}
	if got := explainedWaiting("fr", unreleased, "", now); got != unreleased {
		t.Errorf("sortie sans date : %+v", got)
	}
}

// De bout en bout : la liste de « Mes demandes » rend la raison précisée du
// film que le gestionnaire cherche sans le trouver.
func TestMyRequestsSayWhyAMovieHasNoReleaseYet(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	today := time.Now()
	day := func(offset int) string { return today.AddDate(0, 0, offset).Format(dayLayout) }
	calendarMovieCache.Put(calendarCacheKey(987001, baseMediaLanguage()), calendar.Movie{
		Releases: calendar.ReleaseDays{Theatrical: day(-10), Digital: day(40)},
	})
	calendarMovieCache.Put(calendarCacheKey(987003, baseMediaLanguage()), calendar.Movie{
		Releases: calendar.ReleaseDays{Theatrical: day(-5), Digital: day(20)},
	})
	next := today.Add(42*time.Minute + 30*time.Second).UTC().Format(time.RFC3339)
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": func(w http.ResponseWriter, _ *http.Request) {
			_, _ = w.Write([]byte(`{"requests":[
				{"id":1,"mediaType":"movie","tmdbId":987001,"title":"Film en salle","seasons":[],"status":"approved","requestedAt":"2026-12-01T10:00:00Z","updatedAt":"2026-12-01T10:00:00Z","awaitingRelease":false,
				 "waiting":{"message":"Release non disponible au téléchargement","releaseDate":null,"nextAttemptAt":"` + next + `"}},
				{"id":2,"mediaType":"movie","tmdbId":987002,"title":"Pas partie","seasons":[],"status":"approved","requestedAt":"2026-12-01T09:00:00Z","updatedAt":"2026-12-01T09:00:00Z","awaitingRelease":false,
				 "waiting":{"message":"Cette demande n’est pas encore partie au téléchargement.","releaseDate":null,"nextAttemptAt":null}},
				{"id":3,"mediaType":"movie","tmdbId":987003,"title":"Pas encore approuvé","seasons":[],"status":"pending","requestedAt":"2026-12-01T08:00:00Z","updatedAt":"2026-12-01T08:00:00Z","awaitingRelease":false,"waiting":null}
			],"nextBefore":null}`))
		},
	})
	recorder := httptest.NewRecorder()
	MediaHubMyRequests(recorder, httptest.NewRequest(http.MethodGet, "/api/requests/mine", nil), nil, 3)
	var body myRequestsResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &body); err != nil || len(body.Requests) != 3 {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	waiting := body.Requests[0].Waiting
	if waiting == nil || !strings.HasPrefix(waiting.Message, "Au cinéma depuis le ") ||
		!strings.Contains(waiting.Message, ", sortie numérique le ") ||
		!strings.HasSuffix(waiting.Message, " : aucune release avant. Prochaine recherche dans 42 min.") {
		t.Errorf("raison du film en salle = %+v", waiting)
	}
	if kept := body.Requests[1].Waiting; kept == nil || kept.Message != "Cette demande n’est pas encore partie au téléchargement." {
		t.Errorf("raison d'une demande pas partie = %+v", kept)
	}
	// La date de l'étiquette est celle dont parle la raison : la sortie
	// numérique, pas la salle. Une demande sans raison d'attente la reçoit aussi.
	if got := body.Requests[0].ReleaseDate; got != day(40) {
		t.Errorf("date du film en salle = %q, attendu la sortie numérique %q", got, day(40))
	}
	if got := body.Requests[2].ReleaseDate; got != day(20) {
		t.Errorf("date d'une demande en attente d'approbation = %q, attendu %q", got, day(20))
	}
	// La raison du film en salle nomme déjà ce jour : l'étiquette ne le
	// répète pas. Sans raison, l'étiquette est seule à le dire.
	if !body.Requests[0].ReleaseInReason || body.Requests[2].ReleaseInReason {
		t.Errorf("date dans la raison = %v / %v, attendu true / false",
			body.Requests[0].ReleaseInReason, body.Requests[2].ReleaseInReason)
	}
}

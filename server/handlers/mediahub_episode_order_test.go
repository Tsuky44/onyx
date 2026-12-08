package handlers

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/episodeorder"
	"project-player/server/httpx"
)

// Le découpage des saisons que MediaHub choisit (ADR
// 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub) : Onyx le relit
// à chaque disponibilité, affiche les saisons dans cet ordre et y numérote
// ses demandes.

const blueBoxTMDBID = 207347
const blueBoxGroup = "6ac230bc8528f5c94746ac93"

// storedEpisodeOrder rend le groupe et la source enregistrés pour une série,
// ("", "") quand elle suit l'ordre de diffusion.
func storedEpisodeOrder(t *testing.T, tmdbID int) (groupID, source string) {
	t.Helper()
	err := database.DB.QueryRow(`SELECT group_id, source FROM show_episode_orders WHERE tmdb_id = ?`, tmdbID).Scan(&groupID, &source)
	if err != nil && !strings.Contains(err.Error(), "no rows") {
		t.Fatalf("lecture de l'ordre : %v", err)
	}
	return groupID, source
}

// availabilityWithoutOrder est availability.json tel qu'un MediaHub d'avant
// episodeOrder l'écrit.
func availabilityWithoutOrder(t *testing.T) []byte {
	t.Helper()
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(mediaHubContract(t, "availability.json"), &fields); err != nil {
		t.Fatal(err)
	}
	if _, ok := fields["episodeOrder"]; !ok {
		t.Fatal("availability.json ne porte plus episodeOrder")
	}
	delete(fields, "episodeOrder")
	out, _ := json.Marshal(fields)
	return out
}

func serveAvailability(t *testing.T, tmdbID int, body []byte) {
	t.Helper()
	invalidateMediaHubStatus(tmdbID)
	t.Cleanup(func() { invalidateMediaHubStatus(tmdbID) })
	v1Stub(t, map[string]http.HandlerFunc{
		fmt.Sprintf("GET /availability/%d", tmdbID): func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(body)
		},
	})
}

func TestMediaHubContractAvailabilityTellsTheEpisodeOrder(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	serveAvailability(t, blueBoxTMDBID, mediaHubContract(t, "availability_episode_order.json"))

	got := fetchMediaHubAvailability(blueBoxTMDBID, "tv", httpx.Fast)
	if got == nil || got.EpisodeOrder == nil || got.EpisodeOrder.GroupID != blueBoxGroup ||
		len(got.EpisodeOrder.Seasons) != 2 || got.EpisodeOrder.Seasons[1].EpisodeCount != 12 {
		t.Fatalf("disponibilité lue = %+v", got)
	}
	if groupID, source := storedEpisodeOrder(t, blueBoxTMDBID); groupID != blueBoxGroup || source != episodeorder.SourceMediaHub {
		t.Errorf("ordre retenu = %q (%s), attendu %q (mediahub)", groupID, source, blueBoxGroup)
	}
}

// Un MediaHub d'avant le champ ne dit rien de l'ordre : celui qu'Onyx
// connaît (annoncé par sorraa) reste.
func TestAvailabilityWithoutEpisodeOrderKeepsTheKnownOne(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	if _, err := episodeorder.Set(1399, "g", episodeorder.SourceManager); err != nil {
		t.Fatal(err)
	}
	serveAvailability(t, 1399, availabilityWithoutOrder(t))

	if fetchMediaHubAvailability(1399, "tv", httpx.Fast) == nil {
		t.Fatal("disponibilité illisible")
	}
	if groupID, source := storedEpisodeOrder(t, 1399); groupID != "g" || source != episodeorder.SourceManager {
		t.Errorf("ordre = %q (%s), attendu g (manager)", groupID, source)
	}
}

// groupId "" : MediaHub a choisi l'ordre de diffusion, celui d'avant s'efface.
func TestAvailabilityWithAnEmptyGroupPutsTheShowBackInAiredOrder(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	if _, err := episodeorder.Set(1399, "g", episodeorder.SourceManager); err != nil {
		t.Fatal(err)
	}
	serveAvailability(t, 1399, mediaHubContract(t, "availability.json"))

	if fetchMediaHubAvailability(1399, "tv", httpx.Fast) == nil {
		t.Fatal("disponibilité illisible")
	}
	if groupID, _ := storedEpisodeOrder(t, 1399); groupID != "" {
		t.Errorf("ordre = %q, attendu l'ordre de diffusion", groupID)
	}
}

// La demande de « saison 2 » de Blue Box part avec le groupe dans lequel la
// fiche l'a numérotée : sans lui, MediaHub ne saurait pas qu'il s'agit des
// épisodes 26 à 37 de la diffusion.
func TestMediaHubContractRequestCarriesTheEpisodeOrderTheScreenShowed(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	if _, err := episodeorder.Set(blueBoxTMDBID, blueBoxGroup, episodeorder.SourceMediaHub); err != nil {
		t.Fatal(err)
	}
	sent := false
	v1Stub(t, map[string]http.HandlerFunc{
		"POST /requests": func(w http.ResponseWriter, r *http.Request) {
			body, _ := io.ReadAll(r.Body)
			sameContractJSON(t, "mediahub", mediaHubContract(t, "request_create_episode_group.json"), "request_create_episode_group.json", body)
			sent = true
			w.WriteHeader(http.StatusCreated)
			_, _ = w.Write(mediaHubContract(t, "request_create_response.json"))
		},
	})

	// L'app n'envoie que les numéros affichés ; Onyx ajoute l'ordre.
	var fromApp map[string]json.RawMessage
	if err := json.Unmarshal(mediaHubContract(t, "request_create_episode_group.json"), &fromApp); err != nil {
		t.Fatal(err)
	}
	delete(fromApp, "episodeGroupId")
	appBody, _ := json.Marshal(fromApp)

	recorder := httptest.NewRecorder()
	MediaHubRequest(recorder, httptest.NewRequest(http.MethodPost, "/api/requests", bytes.NewReader(appBody)), nil, 3)
	if recorder.Code != http.StatusCreated || !sent {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestARequestInAiredOrderOrForAMovieGoesOutUntouched(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	if _, err := episodeorder.Set(603, "g", episodeorder.SourceMediaHub); err != nil {
		t.Fatal(err)
	}
	for _, body := range []string{
		`{"tmdbId":1399,"mediaType":"tv","seasons":[1]}`,
		`{"tmdbId":603,"mediaType":"movie"}`,
		`{"tmdbId":207347,"mediaType":"tv","seasons":[2],"episodeGroupId":"autre"}`,
	} {
		if got := withEpisodeGroup([]byte(body)); string(got) != body {
			t.Errorf("%s est parti en %s", body, got)
		}
	}
}

// serveTMDBPaths sert les chemins donnés à la place de TMDB, pour les clients que
// les fiches utilisent ; tout autre hôte (le faux MediaHub) passe.
func serveTMDBPaths(t *testing.T, routes map[string]string) {
	t.Helper()
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	for _, client := range []*http.Client{httpx.Fast, httpx.Standard, httpx.Catalog} {
		previous := client.Transport
		client.Transport = tmdbRoutes{routes: routes, next: previous}
		t.Cleanup(func() { client.Transport = previous })
	}
}

type tmdbRoutes struct {
	routes map[string]string
	next   http.RoundTripper
}

func (f tmdbRoutes) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.URL.Host != "api.themoviedb.org" {
		next := f.next
		if next == nil {
			next = http.DefaultTransport
		}
		return next.RoundTrip(r)
	}
	body, ok := f.routes[strings.TrimPrefix(r.URL.Path, "/3")]
	status := http.StatusOK
	if !ok {
		status, body = http.StatusNotFound, `{}`
	}
	return &http.Response{
		StatusCode: status,
		Header:     http.Header{"Content-Type": {"application/json"}},
		Body:       io.NopCloser(strings.NewReader(body)),
		Request:    r,
	}, nil
}

// blueBoxOnTMDB : une saison de 37 épisodes dans la diffusion, deux (25 + 12)
// dans le groupe « Seasons ».
func blueBoxOnTMDB(t *testing.T) {
	t.Helper()
	var first, second []string
	for e := 1; e <= 37; e++ {
		if e <= 25 {
			first = append(first, fmt.Sprintf(`{"order":%d,"season_number":1,"episode_number":%d}`, e-1, e))
		} else {
			second = append(second, fmt.Sprintf(`{"order":%d,"season_number":1,"episode_number":%d}`, e-26, e))
		}
	}
	serveTMDBPaths(t, map[string]string{
		fmt.Sprintf("/tv/%d", blueBoxTMDBID): `{
			"seasons": [{"season_number":1,"name":"Saison 1","episode_count":37,"poster_path":"/s1.jpg","air_date":"2024-10-03"}],
			"next_episode_to_air": {"air_date":"2099-01-01","season_number":1,"episode_number":30}
		}`,
		"/tv/episode_group/" + blueBoxGroup: `{"groups":[{"order":1,"episodes":[` + strings.Join(first, ",") +
			`]},{"order":2,"episodes":[` + strings.Join(second, ",") + `]}]}`,
	})
	t.Cleanup(func() {
		for _, lang := range []string{"fr", "en"} {
			tmdbSeasonsCache.Delete(fmt.Sprintf("%d/%s", blueBoxTMDBID, lang))
		}
	})
}

// La fiche d'une série que la bibliothèque n'a pas encore : MediaHub dit
// l'ordre, et les saisons se construisent ensuite dans cet ordre, dès la
// première ouverture.
func TestTheRequestScreenShowsTheSeasonsMediaHubChose(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	blueBoxOnTMDB(t)
	serveAvailability(t, blueBoxTMDBID, mediaHubContract(t, "availability_episode_order.json"))

	if fetchMediaHubAvailability(blueBoxTMDBID, "tv", mediaHubHTTPClient) == nil {
		t.Fatal("disponibilité illisible")
	}
	seasons, next, _ := fetchRequestShowSeasons(blueBoxTMDBID, mediaLanguage{code: "fr"})
	if len(seasons) != 2 || seasons[0].EpisodeCount != 25 || seasons[1].Number != 2 || seasons[1].EpisodeCount != 12 {
		t.Fatalf("saisons = %+v", seasons)
	}
	if next == nil || next.SeasonNumber != 2 || next.EpisodeNumber != 5 {
		t.Errorf("l'épisode 30 de la diffusion s'annonce S02E05, got %+v", next)
	}
}

// La fiche d'une série de la bibliothèque lit MediaHub avant de construire
// ses saisons, et les statuts de MediaHub tombent sur les mêmes numéros.
func TestTheLibraryShowReadsTheOrderBeforeItsSeasonsAndNumbersStatusesAlike(t *testing.T) {
	seedRequestUser(t, 3, "lea")
	blueBoxOnTMDB(t)
	serveAvailability(t, blueBoxTMDBID, mediaHubContract(t, "availability_episode_order.json"))
	result, err := database.DB.Exec(`INSERT INTO medias (type, title, tmdb_id, created_at) VALUES ('show', 'Blue Box', ?, ?)`,
		blueBoxTMDBID, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	showID, _ := result.LastInsertId()

	seasons := mergeMissingSeasons(int(showID), nil, mediaLanguage{code: "fr"})
	if len(seasons) != 2 {
		t.Fatalf("saisons = %+v", seasons)
	}
	if seasons[0].EpisodeCount != 25 || seasons[0].RequestStatus != "available" {
		t.Errorf("saison 1 = %+v", seasons[0])
	}
	if seasons[1].SeasonNumber != 2 || seasons[1].EpisodeCount != 12 || seasons[1].RequestStatus != "processing" {
		t.Errorf("saison 2 = %+v", seasons[1])
	}
}

package handlers

import (
	"net/http"
	"testing"

	"project-player/server/notify"
)

func TestTheTestNoticeCarriesARealPoster(t *testing.T) {
	seedPushUser(t, true, true)
	sent := captureNotices(t)
	subscribeNewApp(t)
	seedMedia(t, `INSERT INTO medias (type, title, file_path, poster_url, tmdb_id, created_at) VALUES
		('movie', 'Ancien', '/f/1.mkv', 'https://image.tmdb.org/t/p/w500/ancien.jpg', 1, '2026-01-01 00:00:00'),
		('movie', 'Récent', '/f/2.mkv', 'https://image.tmdb.org/t/p/w500/recent.jpg', 2, '2026-02-01 00:00:00'),
		('movie', 'Sans affiche', '/f/3.mkv', '', 3, '2026-03-01 00:00:00'),
		('show', 'Série', NULL, 'https://image.tmdb.org/t/p/w500/serie.jpg', 4, '2026-01-01 00:00:00')`)

	recorder := noticeCall(t, as(1, SendNoticeSample), http.MethodPost, "", map[string]any{"kind": notify.RequestSent})
	if recorder.Code != http.StatusNoContent || len(sent.messages) != 1 {
		t.Fatalf("HTTP %d, %d message(s)", recorder.Code, len(sent.messages))
	}
	got := sent.messages[0]
	if got.MediaTitle != "Récent" || got.TMDBID != 2 || got.PosterPath == nil || *got.PosterPath != "/recent.jpg" {
		t.Errorf("envoyé : %+v", got)
	}

	// L'aperçu de la page montre ce que l'essai enverra.
	page := readAnswer[noticeSettings](t, noticeCall(t, as(1, GetNoticeSettings), http.MethodGet, "", nil))
	for _, kind := range page.Kinds {
		if kind.Kind == notify.NewEpisode && (kind.Sample.PosterPath == nil || *kind.Sample.PosterPath != "/serie.jpg") {
			t.Errorf("aperçu : %+v", kind.Sample)
		}
	}
}

func TestAnEmptyLibraryStillHasExamples(t *testing.T) {
	seedPushUser(t, true, true)
	if got := sampleTitles(1); got.Film.Name != notify.InventedTitles().Film.Name || got.Film.PosterPath != nil {
		t.Errorf("exemple : %+v", got.Film)
	}
}

package handlers

import (
	"reflect"
	"testing"

	"project-player/server/database"
)

func TestSessionsDetailEveryPlayOfThePeriodAndTheOneBefore(t *testing.T) {
	fx := seedPersonalStats(t)
	p, err := computePersonalStats(3, newStatsWindow(7, 120, fx.now), false)
	if err != nil {
		t.Fatal(err)
	}
	s := p.Sessions
	if s == nil || len(s.Plays) != 5 {
		t.Fatalf("sessions = %+v ; attendu quatre lectures, et celle de la semaine d'avant", s)
	}
	if len(s.Titles) != 3 || len(s.Devices) != 2 {
		t.Fatalf("titres = %+v, appareils = %+v", s.Titles, s.Devices)
	}

	severance := s.Titles[s.Plays[0].Title]
	if severance.ID != fx.showID || severance.Movie || severance.PosterURL != "/sev.jpg" || severance.Year != 2022 {
		t.Fatalf("Severance = %+v", severance)
	}
	if severance.EpisodesSeen != 2 || severance.EpisodesTotal != 2 {
		t.Fatalf("avancement = %d / %d", severance.EpisodesSeen, severance.EpisodesTotal)
	}
	// Sci-Fi & Fantasy se replie sur la science-fiction et le fantastique.
	if want := []int{18, 878, 14}; !reflect.DeepEqual(severance.Genres, want) {
		t.Fatalf("genres = %v ; attendu %v", severance.Genres, want)
	}
	if tenet := s.Titles[s.Plays[1].Title]; tenet.Title != "Tenet" || !tenet.Movie || tenet.Percent != 50 {
		t.Fatalf("Tenet = %+v", tenet)
	}
	if d := s.Devices[s.Plays[0].Device]; d.Name != "Salon" || d.Client != "Android TV" {
		t.Fatalf("appareil = %+v", d)
	}

	last := s.Plays[4]
	// 19 h UTC, deux heures plus tard sur l'appareil.
	if last.At != "2026-09-14T21:00:00" || last.Watched != 3000 || last.Media != fx.episode2 {
		t.Fatalf("dernière lecture = %+v", last)
	}
}

func TestSessionsFromTheBeginningStopAtTheFirstPlay(t *testing.T) {
	fx := seedPersonalStats(t)
	p, err := computePersonalStats(3, newStatsWindow(41, 0, fx.now), true)
	if err != nil {
		t.Fatal(err)
	}
	if len(p.Sessions.Plays) != 6 {
		t.Fatalf("lectures = %d", len(p.Sessions.Plays))
	}
}

func TestSessionsKeepTitlesThatLeftTheCatalogue(t *testing.T) {
	fx := seedPersonalStats(t)
	if _, err := database.DB.Exec(`DELETE FROM medias WHERE id = ?`, fx.tenetID); err != nil {
		t.Fatal(err)
	}
	p, err := computePersonalStats(3, newStatsWindow(7, 0, fx.now), false)
	if err != nil {
		t.Fatal(err)
	}
	for _, play := range p.Sessions.Plays {
		title := p.Sessions.Titles[play.Title]
		if title.Title != "Tenet" {
			continue
		}
		if title.ID != 0 || play.Media >= 0 {
			t.Fatalf("Tenet effacé = %+v, séance %+v ; rien à ouvrir, mais toujours compté", title, play)
		}
		return
	}
	t.Fatal("la séance d'un titre effacé a disparu")
}

func TestListsStayShortWhileSessionsKnowEveryTitle(t *testing.T) {
	fx := seedPersonalStats(t)
	for i := 0; i < moviesShown+2; i++ {
		res, err := database.DB.Exec(`INSERT INTO medias (type, title, file_path, duration) VALUES ('movie', 'Film', ?, 6000)`, "/f"+string(rune('a'+i)))
		if err != nil {
			t.Fatal(err)
		}
		id, _ := res.LastInsertId()
		if _, err := database.DB.Exec(`INSERT INTO progressions (user_id, media_id, current_position_seconds, is_finished) VALUES (3, ?, 1500, 0)`, id); err != nil {
			t.Fatal(err)
		}
		if _, err := database.DB.Exec(`INSERT INTO playback_history (user_id, media_id, media_type, title, started_at, ended_at, watched_seconds, duration_seconds)
			VALUES (3, ?, 'movie', 'Film', ?, ?, 1500, 6000)`, id, historyStamp(fx.now), historyStamp(fx.now)); err != nil {
			t.Fatal(err)
		}
	}
	p, err := computePersonalStats(3, newStatsWindow(7, 0, fx.now), false)
	if err != nil {
		t.Fatal(err)
	}
	if len(p.UnfinishedMovies) != moviesShown {
		t.Fatalf("à finir = %d", len(p.UnfinishedMovies))
	}
	percents := 0
	for _, title := range p.Sessions.Titles {
		if title.Percent > 0 {
			percents++
		}
	}
	if percents != moviesShown+3 { // Tenet en plus
		t.Fatalf("titres avec un avancement = %d", percents)
	}
}

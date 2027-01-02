package handlers

import (
	"fmt"
	"testing"
	"time"

	"project-player/server/database"
)

// La limite porte sur les plateformes, pas sur leurs versions : appliquée avant
// le regroupement, elle perdait les lectures des versions au-delà de la huitième,
// et la carte Applications n'atteignait plus le total de la période.
func TestPlaybackStatsCountsEveryClientVersionBeforeLimiting(t *testing.T) {
	fx := setupActivityTestDB(t)
	insert := func(client string, watched int) {
		t.Helper()
		started := historyStamp(fx.clock.Add(-time.Hour))
		if _, err := database.DB.Exec(`INSERT INTO playback_history (user_id, media_id, media_type, title,
			client, play_method, started_at, ended_at, watched_seconds) VALUES (1, ?, 'movie', 'Dune', ?, 'direct', ?, ?, ?)`,
			fx.movieID, client, started, started, watched); err != nil {
			t.Fatalf("insert %s: %v", client, err)
		}
	}

	// Douze versions d'Android TV, et un iOS moins regardé que chacune d'elles.
	for i := 0; i < 12; i++ {
		insert(fmt.Sprintf("Android TV 1.4.%d", i), 1000)
	}
	insert("iOS 1.4.3", 600)

	stats, err := computePlaybackStats(0, 7, 120, fx.clock, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(stats.Clients) != 2 || stats.Clients[0].Label != "Android TV" || stats.Clients[0].Plays != 12 ||
		stats.Clients[0].Watched != 12000 || stats.Clients[1].Label != "iOS" || stats.Clients[1].Watched != 600 {
		t.Fatalf("clients = %+v", stats.Clients)
	}

	// La liste rendue reste bornée, une fois les versions réunies.
	for i := 0; i < 10; i++ {
		insert(fmt.Sprintf("Plateforme%d 1.0", i), 100+i)
	}
	stats, err = computePlaybackStats(0, 7, 120, fx.clock, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(stats.Clients) != maxStatsClients || stats.Clients[0].Label != "Android TV" || stats.Clients[2].Label != "Plateforme9" {
		t.Fatalf("clients bornés = %+v", stats.Clients)
	}
}

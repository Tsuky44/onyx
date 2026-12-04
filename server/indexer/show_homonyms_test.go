package indexer

import (
	"testing"

	"project-player/server/database"
)

func showIDOfEpisode(t *testing.T, episodeID int) int {
	t.Helper()
	var id int
	err := database.DB.QueryRow(`
		SELECT season.parent_id
		FROM medias ep
		JOIN medias season ON ep.parent_id = season.id AND season.type = 'season'
		WHERE ep.id = ?`, episodeID).Scan(&id)
	if err != nil {
		t.Fatalf("show of episode %d: %v", episodeID, err)
	}
	return id
}

func TestSameShowIdentity_HomonymsStayApart(t *testing.T) {
	tests := []struct {
		name                         string
		rowTMDB, rowYear, tmdb, year int
		want                         bool
	}{
		{"fiches TMDB différentes", 111110, 2023, 37854, 1999, false},
		{"même fiche TMDB", 37854, 1999, 37854, 1999, true},
		{"années trop éloignées sans fiche", 0, 2023, 0, 1999, false},
		{"un an d'écart toléré", 0, 2023, 0, 2022, true},
		{"rien pour départager", 0, 0, 0, 0, true},
		{"fiche absente en base, année concordante", 0, 1999, 37854, 1999, true},
	}
	for _, tt := range tests {
		if got := sameShowIdentity(tt.rowTMDB, tt.rowYear, tt.tmdb, tt.year); got != tt.want {
			t.Errorf("%s: got %v, want %v", tt.name, got, tt.want)
		}
	}
}

// Les deux dossiers One Piece avaient été rangés sous une seule série. Le
// re-rattachement doit rendre à chaque dossier sa propre série.
func TestRelinkEpisodesToShows_SplitsHomonymFolders(t *testing.T) {
	setupMovieDB(t)
	root := "/media/Series"

	merged := insertShow(t, "ONE PIECE")
	if _, err := database.DB.Exec(
		`UPDATE medias SET release_date = '2023-08-31' WHERE id = ?`, merged,
	); err != nil {
		t.Fatal(err)
	}
	season := insertSeason(t, merged, 1)
	live := insertEpisode(t, season, "S01E01", root+"/ONE PIECE (2023) (2023)/Saison 1/ONE PIECE S01E01.mkv")
	anime := insertEpisode(t, season, "S01E01", root+"/One Piece (1999)/Saison 1/One Piece S01E01.mkv")

	RelinkEpisodesToShows(root)

	if showIDOfEpisode(t, live) != merged {
		t.Fatal("l'épisode 2023 doit rester sous la série 2023")
	}
	if showIDOfEpisode(t, anime) == merged {
		t.Fatal("l'épisode 1999 est resté sous la série 2023 : les homonymes sont encore fusionnés")
	}
}

func TestDedupeDuplicateShows_KeepsDistinctTMDBHomonyms(t *testing.T) {
	setupMovieDB(t)

	anime := insertShow(t, "One Piece")
	live := insertShow(t, "ONE PIECE")
	for id, tmdb := range map[int]int{anime: 37854, live: 111110} {
		if _, err := database.DB.Exec(`UPDATE medias SET tmdb_id = ? WHERE id = ?`, tmdb, id); err != nil {
			t.Fatal(err)
		}
		insertEpisode(t, insertSeason(t, id, 1), "S01E01", "/media/Series/x"+string(rune('a'+id))+"/S01E01.mkv")
	}

	dedupeDuplicateShows()

	var shows int
	if err := database.DB.QueryRow(`SELECT COUNT(*) FROM medias WHERE type = 'show'`).Scan(&shows); err != nil {
		t.Fatal(err)
	}
	if shows != 2 {
		t.Fatalf("shows = %d, want 2 : deux fiches TMDB distinctes ne sont pas des doublons", shows)
	}
}

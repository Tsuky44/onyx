package watchlists

import (
	"errors"
	"testing"

	"project-player/server/models"
)

// Les saisons d'une série se rangent seules dans une liste (ADR
// 2026-12-07-fytroz-une-saison-se-range-dans-une-liste).

// seedLoki range une série de deux saisons : la première a deux épisodes sur
// le disque, la seconde un seul ; la troisième n'existe que chez TMDB.
func seedLoki(t *testing.T, s *Store) {
	t.Helper()
	for _, stmt := range []string{
		`INSERT INTO medias (id, type, title, tmdb_id, poster_url) VALUES (30, 'show', 'Loki', 84958, '/posters/loki.jpg')`,
		`INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (31, 'season', 'Saison 1', 30, 1)`,
		`INSERT INTO medias (id, type, title, parent_id, season_number) VALUES (32, 'season', 'Saison 2', 30, 2)`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (33, 'episode', 'S1E1', 31, 1, '/l11.mkv')`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (34, 'episode', 'S1E2', 31, 2, '/l12.mkv')`,
		`INSERT INTO medias (id, type, title, parent_id, episode_number, file_path) VALUES (35, 'episode', 'S2E1', 32, 1, '/l21.mkv')`,
	} {
		if _, err := s.db.Exec(stmt); err != nil {
			t.Fatalf("seed Loki: %v", err)
		}
	}
}

func itemOf(t *testing.T, detail models.WatchListDetail, id int) models.WatchListItem {
	t.Helper()
	for _, it := range detail.Items {
		if it.ID == id {
			return it
		}
	}
	t.Fatalf("élément %d absent de la liste", id)
	return models.WatchListItem{}
}

func TestASeriesAndEachOfItsSeasonsAreSeparateItems(t *testing.T) {
	s := newTestStore(t)
	seedLoki(t, s)
	list := mustCreate(t, s, alice, "Marvel", false)

	whole, err := s.AddServerMedia(alice, list.ID, 30)
	if err != nil {
		t.Fatal(err)
	}
	one, err := s.AddServerSeason(alice, list.ID, 30, 1)
	if err != nil {
		t.Fatal(err)
	}
	two, err := s.AddCatalogTitle(alice, list.ID, CatalogTitle{MediaType: "tv", TMDBID: 84958, Title: "Loki", Season: 2})
	if err != nil {
		t.Fatal(err)
	}
	if whole.ID == one.ID || one.ID == two.ID || whole.SeasonNumber != 0 || one.SeasonNumber != 1 || two.SeasonNumber != 2 {
		t.Fatalf("série %+v, saison 1 %+v, saison 2 %+v : trois éléments distincts", whole, one, two)
	}
	if one.Title != "Loki" || one.MediaType != "show" || one.MediaID != 30 || one.TMDBID != 84958 {
		t.Fatalf("saison 1 = %+v : elle garde le titre et la fiche de sa série", one)
	}

	// La même saison ne se double pas, qu'elle vienne de la fiche ou du
	// catalogue.
	again, err := s.AddCatalogTitle(alice, list.ID, CatalogTitle{MediaType: "show", TMDBID: 84958, Title: "Loki", Season: 1})
	if err != nil || again.ID != one.ID {
		t.Fatalf("saison 1 ajoutée deux fois : %+v, %v", again, err)
	}
	if detail, err := s.Get(alice, list.ID); err != nil || len(detail.Items) != 3 {
		t.Fatalf("la liste a %d éléments, veut 3 (%v)", len(detail.Items), err)
	}

	// La feuille « Ajouter à une liste » d'une fiche parle de la série entière.
	lists, err := s.Lists(alice, &Probe{MediaID: 30})
	if err != nil {
		t.Fatal(err)
	}
	for _, l := range lists.Mine {
		if l.ID == list.ID && (l.ContainsItemID == nil || *l.ContainsItemID != whole.ID) {
			t.Fatalf("la série est portée par l'élément %v, veut %d", l.ContainsItemID, whole.ID)
		}
	}
	if err := s.RemoveItem(alice, list.ID, whole.ID); err != nil {
		t.Fatal(err)
	}
	lists, _ = s.Lists(alice, &Probe{MediaType: "tv", TMDBID: 84958})
	for _, l := range lists.Mine {
		if l.ID == list.ID && *l.ContainsItemID != 0 {
			t.Fatalf("une saison passe pour la série entière : élément %d", *l.ContainsItemID)
		}
	}
}

func TestOnlyAShowHasSeasons(t *testing.T) {
	s := newTestStore(t)
	seedLoki(t, s)
	list := mustCreate(t, s, alice, "Marvel", false)
	for name, add := range map[string]func() error{
		"un film du serveur": func() error { _, err := s.AddServerSeason(alice, list.ID, 10, 1); return err },
		"un film du catalogue": func() error {
			_, err := s.AddCatalogTitle(alice, list.ID, CatalogTitle{MediaType: "movie", TMDBID: 603, Title: "Matrix", Season: 1})
			return err
		},
		"une saison négative": func() error { _, err := s.AddServerSeason(alice, list.ID, 30, -1); return err },
		"une saison hors borne": func() error {
			_, err := s.AddServerSeason(alice, list.ID, 30, MaxSeasonNumber+1)
			return err
		},
	} {
		if err := add(); !errors.Is(err, ErrInvalid) {
			t.Errorf("%s : %v, veut ErrInvalid", name, err)
		}
	}
}

// « Vu » et le prochain épisode d'une saison ne lisent que cette saison, et
// une saison dont le serveur n'a aucun épisode reste à demander.
func TestASeasonIsWatchedOnItsOwnEpisodes(t *testing.T) {
	s := newTestStore(t)
	seedLoki(t, s)
	list := mustCreate(t, s, alice, "Marvel", false)
	one, _ := s.AddServerSeason(alice, list.ID, 30, 1)
	two, _ := s.AddServerSeason(alice, list.ID, 30, 2)
	three, err := s.AddServerSeason(alice, list.ID, 30, 3)
	if err != nil {
		t.Fatal(err)
	}
	whole, _ := s.AddServerMedia(alice, list.ID, 30)
	if three.MediaID != 0 {
		t.Fatalf("saison 3 = %+v : le serveur n'en a aucun épisode, elle reste à demander", three)
	}

	finish(t, s, alice, 33)
	finish(t, s, alice, 34)
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	s1, s2, s3, all := itemOf(t, detail, one.ID), itemOf(t, detail, two.ID), itemOf(t, detail, three.ID), itemOf(t, detail, whole.ID)
	if !s1.Watched || s1.EpisodesTotal != 2 || s1.EpisodesWatched != 2 || s1.NextEpisodeNumber != 0 {
		t.Fatalf("saison 1 = %+v : vue, deux épisodes sur deux", s1)
	}
	if s2.Watched || s2.EpisodesTotal != 1 || s2.EpisodesWatched != 0 || s2.NextEpisodeSeason != 2 || s2.NextEpisodeNumber != 1 {
		t.Fatalf("saison 2 = %+v : à voir, à partir de S2E1", s2)
	}
	if s3.Watched || s3.MediaID != 0 || s3.EpisodesTotal != 0 {
		t.Fatalf("saison 3 = %+v : absente du serveur", s3)
	}
	if all.Watched || all.EpisodesTotal != 3 || all.EpisodesWatched != 2 || all.NextEpisodeSeason != 2 || all.NextEpisodeNumber != 1 {
		t.Fatalf("série = %+v : deux épisodes vus sur trois, la suite en S2E1", all)
	}
	// Trois éléments sur le serveur (deux saisons, la série), un de vu, et la
	// lecture reprend à la saison 2.
	if detail.OnServerCount != 3 || detail.WatchedCount != 1 || detail.NextItem == nil ||
		detail.NextItem.ID != two.ID || detail.NextItem.SeasonNumber != 2 || detail.NextItem.MediaID != 30 {
		t.Fatalf("résumé = %d sur le serveur, %d vus, suite %+v", detail.OnServerCount, detail.WatchedCount, detail.NextItem)
	}
}

func TestABatchRangesSeasonsBetweenFilms(t *testing.T) {
	s := newTestStore(t)
	seedLoki(t, s)
	list := mustCreate(t, s, alice, "Marvel", false)
	_, err := s.AddBatch(alice, list.ID, []BatchSection{{Name: "Phase 4", Titles: []BatchTitle{
		{MediaID: 10},
		{MediaID: 30, Season: 1},
		{Catalog: CatalogTitle{MediaType: "tv", TMDBID: 84958, Title: "Loki"}, Season: 2},
		{Catalog: CatalogTitle{MediaType: "movie", TMDBID: 603, Title: "Matrix"}, Season: 0},
	}}})
	if err != nil {
		t.Fatal(err)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	seasons := map[int]bool{}
	for _, it := range detail.Items {
		if it.MediaType == "show" {
			seasons[it.SeasonNumber] = true
		}
	}
	if len(detail.Items) != 3 || !seasons[1] || !seasons[2] {
		t.Fatalf("éléments = %+v : le film une fois, et les saisons 1 et 2", detail.Items)
	}
	if _, err := s.AddBatch(alice, list.ID, []BatchSection{{Titles: []BatchTitle{{MediaID: 10, Season: 2}}}}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("une saison de film : %v, veut ErrInvalid", err)
	}
}

// L'assistant découpe une série déjà rangée : ses saisons la remplacent, et
// l'annulation la remet où elle était.
func TestSeasonsReplaceTheWholeSeriesAndUndoPutsItBack(t *testing.T) {
	s := newTestStore(t)
	seedLoki(t, s)
	list := mustCreate(t, s, alice, "Marvel", false)
	phase, err := s.CreateSection(alice, list.ID, "Phase 4")
	if err != nil {
		t.Fatal(err)
	}
	whole, err := s.AddServerMedia(alice, list.ID, 30)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.ArrangeItems(alice, list.ID, phase.ID, []int{whole.ID}); err != nil {
		t.Fatal(err)
	}
	lot := []BatchSection{{Name: "Phase 5", Titles: []BatchTitle{{MediaID: 30, Season: 1}, {MediaID: 30, Season: 2}}}}

	// Sans le demander, la série reste à côté de ses saisons.
	kept, err := s.AddBatch(alice, list.ID, lot)
	if err != nil || len(kept.Replaced) != 0 || len(kept.ItemIDs) != 2 {
		t.Fatalf("lot ordinaire = %+v, %v", kept, err)
	}
	if err := s.UndoBatch(alice, list.ID, kept); err != nil {
		t.Fatal(err)
	}

	batch, err := s.AddBatchReplacing(alice, list.ID, lot)
	if err != nil {
		t.Fatal(err)
	}
	if len(batch.ItemIDs) != 2 || len(batch.Replaced) != 1 {
		t.Fatalf("lot = %+v : deux saisons entrent, la série sort", batch)
	}
	gone := batch.Replaced[0]
	if gone.MediaID != 30 || gone.TMDBID != 84958 || gone.SectionID != phase.ID || gone.Position <= 0 {
		t.Fatalf("série retirée = %+v", gone)
	}
	detail, err := s.Get(alice, list.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(detail.Items) != 2 || detail.Items[0].SeasonNumber == 0 || detail.Items[1].SeasonNumber == 0 {
		t.Fatalf("liste = %+v : il ne reste que les saisons", detail.Items)
	}

	if err := s.UndoBatch(alice, list.ID, batch); err != nil {
		t.Fatal(err)
	}
	if detail, err = s.Get(alice, list.ID); err != nil {
		t.Fatal(err)
	}
	if len(detail.Items) != 1 || detail.Items[0].SeasonNumber != 0 || detail.Items[0].MediaID != 30 ||
		detail.Items[0].SectionID != phase.ID {
		t.Fatalf("après annulation = %+v : la série est revenue dans sa catégorie", detail.Items)
	}

	// Un lot qui apporte la série entière avec ses saisons la garde.
	both, err := s.AddBatchReplacing(alice, list.ID, []BatchSection{{Titles: []BatchTitle{
		{Catalog: CatalogTitle{MediaType: "tv", TMDBID: 1403, Title: "Agents of SHIELD"}},
		{Catalog: CatalogTitle{MediaType: "tv", TMDBID: 1403, Title: "Agents of SHIELD"}, Season: 1},
	}}})
	if err != nil || len(both.Replaced) != 0 || len(both.ItemIDs) != 2 {
		t.Fatalf("série et saison du même lot = %+v, %v", both, err)
	}
}

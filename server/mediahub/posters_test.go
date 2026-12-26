package mediahub

import (
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"
)

func TestUsablePosterKeepsWhatTheAppCanShow(t *testing.T) {
	cases := []struct{ raw, want string }{
		{"/got.jpg", "/got.jpg"},
		{" /got.jpg ", "/got.jpg"},
		{"https://image.tmdb.org/t/p/w500/got.jpg", "/got.jpg"},
		{"http://image.tmdb.org/t/p/original/got.png?x=1", "/got.png"},
		{"https://artworks.thetvdb.com/banners/got.jpg", "https://artworks.thetvdb.com/banners/got.jpg"},
		// Radarr et Sonarr commencent par « / » comme TMDB.
		{"/MediaCover/12/poster.jpg?lastWrite=1", ""},
		{"/api/v3/mediacover/12/poster.jpg", ""},
		{"http://radarr:7878/MediaCover/12/poster.jpg", ""},
		{"null", ""},
		{"undefined", ""},
		{"", ""},
	}
	for _, c := range cases {
		got := usablePoster(&c.raw)
		if c.want == "" {
			if got != nil {
				t.Errorf("usablePoster(%q) = %q, attendu nil", c.raw, *got)
			}
			continue
		}
		if got == nil || *got != c.want {
			t.Errorf("usablePoster(%q) = %v, attendu %q", c.raw, got, c.want)
		}
	}
	if usablePoster(nil) != nil {
		t.Error("une affiche absente reste absente")
	}
}

// Une affiche vide ou de Radarr sur la première saison masquait celle des
// autres : le lot prend la première qui s'affiche.
func TestGroupLotsTakesTheFirstPosterThatShows(t *testing.T) {
	lots := GroupLots([]Request{
		{ID: 3, MediaType: "tv", TMDBID: 1399, PosterPath: strptr(""), Seasons: []int{3}, Requester: "lea"},
		{ID: 2, MediaType: "tv", TMDBID: 1399, PosterPath: strptr("/MediaCover/9/poster.jpg"), Seasons: []int{2}, Requester: "lea"},
		{ID: 1, MediaType: "tv", TMDBID: 1399, PosterPath: strptr("https://image.tmdb.org/t/p/w500/got.jpg"), Seasons: []int{1}, Requester: "lea"},
	})
	if len(lots) != 1 || lots[0].PosterPath == nil || *lots[0].PosterPath != "/got.jpg" {
		t.Fatalf("lots = %+v", lots)
	}
}

// settle attend que le complément n'ait plus rien à lire.
func settle(t *testing.T, p *Posters) {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		p.mu.Lock()
		idle := p.workers == 0 && len(p.queue) == 0 && len(p.pending) == 0
		p.mu.Unlock()
		if idle {
			return
		}
		time.Sleep(time.Millisecond)
	}
	t.Fatal("le complément ne se termine pas")
}

// Une notification ne repasse pas : elle attend l'affiche au lieu de partir sans.
func TestANoticeWaitsForThePosterItDoesNotHave(t *testing.T) {
	calls := 0
	p := NewPosters(func(_ string, tmdbID int) (TitleFacts, error) {
		calls++
		if tmdbID == 404 {
			return TitleFacts{}, nil
		}
		return TitleFacts{Poster: "/tmdb.jpg"}, nil
	})
	for _, c := range []struct {
		name  string
		p     *Posters
		id    int
		known []*string
		want  string
		calls int
	}{
		{"la sienne", p, 1, []*string{strptr("/a.jpg"), strptr("/b.jpg")}, "/a.jpg", 0},
		{"celle de l'étape d'avant", p, 1, []*string{strptr("/MediaCover/1/poster.jpg"), strptr("/b.jpg")}, "/b.jpg", 0},
		{"celle de TMDB", p, 1, []*string{nil, nil}, "/tmdb.jpg", 1},
		{"TMDB n'est lu qu'une fois", p, 1, nil, "/tmdb.jpg", 1},
		{"aucune", p, 404, nil, "", 2},
		{"aucune, sans redemander", p, 404, nil, "", 2},
		{"sans complément", nil, 1, nil, "", 2},
	} {
		got := ""
		if poster := c.p.Wait("movie", c.id, c.known...); poster != nil {
			got = *poster
		}
		if got != c.want || calls != c.calls {
			t.Errorf("%s : %q après %d lectures, attendu %q après %d", c.name, got, calls, c.want, c.calls)
		}
	}
}

func TestPostersFillWithoutMakingTheListWait(t *testing.T) {
	var mu sync.Mutex
	calls, running, most := map[string]int{}, 0, 0
	release := make(chan struct{})
	p := NewPosters(func(mediaType string, tmdbID int) (TitleFacts, error) {
		mu.Lock()
		calls[AvailabilityKey(mediaType, tmdbID)]++
		running++
		most = max(most, running)
		mu.Unlock()
		<-release
		mu.Lock()
		running--
		mu.Unlock()
		return TitleFacts{Poster: fmt.Sprintf("/%s-%d.jpg", mediaType, tmdbID)}, nil
	})
	list := func() []Lot {
		// Matrix est là, avec son affiche : rien à lire pour lui.
		lots := []Lot{{MediaType: "movie", TMDBID: 603, PosterPath: strptr("/matrix.jpg"), Status: "available"}, {MediaType: "tv", TMDBID: 7}}
		for id := 1; id <= 30; id++ {
			lots = append(lots, Lot{MediaType: "movie", TMDBID: id})
		}
		return lots
	}
	// Quatre sondages pendant que TMDB ne répond pas : aucun n'attend, et
	// aucun titre ne part deux fois.
	for poll := 0; poll < 4; poll++ {
		lots := list()
		p.Complete(lots)
		if lots[1].PosterPath != nil {
			t.Fatal("une affiche pas encore lue doit rester absente")
		}
	}
	close(release)
	settle(t, p)

	lots := list()
	p.Complete(lots)
	if *lots[0].PosterPath != "/matrix.jpg" {
		t.Errorf("l'affiche du compagnon doit rester : %q", *lots[0].PosterPath)
	}
	for _, lot := range lots[1:] {
		if want := fmt.Sprintf("/%s-%d.jpg", lot.MediaType, lot.TMDBID); lot.PosterPath == nil || *lot.PosterPath != want {
			t.Fatalf("affiche de %s %d = %v", lot.MediaType, lot.TMDBID, lot.PosterPath)
		}
	}
	entries := []FeedEntry{{MediaType: "tv", TMDBID: 7}}
	p.CompleteFeed(entries)
	if entries[0].PosterPath == nil || *entries[0].PosterPath != "/tv-7.jpg" {
		t.Errorf("flux = %+v", entries[0])
	}
	if most > posterFanOut {
		t.Errorf("%d appels en même temps, %d au plus", most, posterFanOut)
	}
	if len(calls) != 31 || calls["movie:603"] != 0 {
		t.Errorf("appels = %v", calls)
	}
	for key, n := range calls {
		if n != 1 {
			t.Errorf("%s lu %d fois", key, n)
		}
	}
}

// Sans affiche, en panne, ou en panique : le titre ne se redemande pas au
// sondage suivant, et les autres passent quand même.
func TestPostersLeaveATitleAloneAfterAFailure(t *testing.T) {
	var mu sync.Mutex
	calls := map[int]int{}
	p := NewPosters(func(_ string, tmdbID int) (TitleFacts, error) {
		mu.Lock()
		calls[tmdbID]++
		mu.Unlock()
		switch tmdbID {
		case 1:
			return TitleFacts{}, nil
		case 2:
			return TitleFacts{}, errors.New("tmdb muet")
		case 3:
			panic("fiche mal formée")
		}
		return TitleFacts{Poster: "/ok.jpg"}, nil
	})
	lots := []Lot{}
	for poll := 0; poll < 5; poll++ {
		lots = []Lot{}
		for id := 1; id <= 8; id++ {
			lots = append(lots, Lot{MediaType: "movie", TMDBID: id})
		}
		p.Complete(lots)
		settle(t, p)
	}
	for id := 1; id <= 8; id++ {
		if calls[id] != 1 {
			t.Errorf("titre %d lu %d fois", id, calls[id])
		}
		if got := lots[id-1].PosterPath; (got != nil) != (id > 3) {
			t.Errorf("titre %d : affiche %v", id, got)
		}
	}
}

// Un titre encore en route reçoit sa date de sortie, même avec l'affiche du
// compagnon ; un titre arrivé ou refusé n'en a que faire, et la date que le
// compagnon donne déjà reste la sienne.
func TestPostersDateTheTitlesStillOnTheirWay(t *testing.T) {
	var mu sync.Mutex
	calls := map[int]int{}
	p := NewPosters(func(_ string, tmdbID int) (TitleFacts, error) {
		mu.Lock()
		calls[tmdbID]++
		mu.Unlock()
		return TitleFacts{Poster: "/tmdb.jpg", ReleaseDate: fmt.Sprintf("2026-12-%02d", tmdbID)}, nil
	})
	list := func() []Lot {
		return []Lot{
			{MediaType: "movie", TMDBID: 18, PosterPath: strptr("/hub.jpg"), Status: "approved"},
			{MediaType: "tv", TMDBID: 19, Status: "pending"},
			{MediaType: "movie", TMDBID: 20, PosterPath: strptr("/hub.jpg"), Status: "available"},
			{MediaType: "movie", TMDBID: 21, PosterPath: strptr("/hub.jpg"), Status: "declined"},
			{MediaType: "movie", TMDBID: 22, PosterPath: strptr("/hub.jpg"), Status: "processing", ReleaseDate: "2027-01-01"},
		}
	}
	p.Complete(list())
	settle(t, p)
	lots := list()
	p.Complete(lots)
	if lots[0].ReleaseDate != "2026-12-18" || *lots[0].PosterPath != "/hub.jpg" {
		t.Errorf("film en route = %+v", lots[0])
	}
	if lots[1].ReleaseDate != "2026-12-19" || lots[1].PosterPath == nil || *lots[1].PosterPath != "/tmdb.jpg" {
		t.Errorf("série en route = %+v", lots[1])
	}
	for _, lot := range lots[2:4] {
		if lot.ReleaseDate != "" {
			t.Errorf("%d : %s n'attend plus de sortie", lot.TMDBID, lot.Status)
		}
	}
	if lots[4].ReleaseDate != "2027-01-01" {
		t.Errorf("la date du compagnon doit rester : %q", lots[4].ReleaseDate)
	}
	if calls[20] != 0 || calls[21] != 0 || calls[22] != 0 {
		t.Errorf("appels = %v", calls)
	}
}

// Sans complément branché (les tests, un compagnon absent), rien ne bouge.
func TestNilPostersLeaveTheListAsItIs(t *testing.T) {
	var p *Posters
	lots := []Lot{{MediaType: "movie", TMDBID: 1}, {MediaType: "movie", TMDBID: 2, PosterPath: strptr("/a.jpg")}}
	p.Complete(lots)
	if lots[0].PosterPath != nil || *lots[1].PosterPath != "/a.jpg" {
		t.Fatalf("lots = %+v", lots)
	}
}

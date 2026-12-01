package mediahub

import (
	"log"
	"regexp"
	"strings"
	"sync"
	"time"

	"project-player/server/safego"
	"project-player/server/ttlcache"
)

// Les affiches des demandes. MediaHub a longtemps enregistré une demande sans
// son affiche (celle faite depuis son interface web, celle importée de
// Jellyseerr), et « Toutes les demandes » en montrait des suites de cartes
// vides. MediaHub les complète désormais lui-même ; Onyx le fait pour les
// compagnons qu'on ne met pas à jour (un MediaHub plus ancien, OnyxHub, une
// fiche que Seerr n'a pas rendue).

var (
	tmdbImageURL  = regexp.MustCompile(`(?i)^https?://image\.tmdb\.org/t/p/[^/]+(/[^/?#]+)`)
	tmdbImagePath = regexp.MustCompile(`(?i)^/[^/]+\.(jpe?g|png|webp|svg)$`)
)

// usablePoster rend l'affiche telle que l'app sait la montrer : un chemin TMDB
// (une adresse TMDB complète s'y ramène, l'app la préfixait une seconde fois)
// ou l'adresse complète d'un autre hôte. nil pour le reste, dont les chemins de
// Radarr et Sonarr (/MediaCover/…), qui commencent par « / » comme ceux de
// TMDB et ne mènent nulle part.
func usablePoster(raw *string) *string {
	if raw == nil {
		return nil
	}
	value := strings.TrimSpace(*raw)
	if strings.Contains(strings.ToLower(value), "mediacover") {
		return nil
	}
	if match := tmdbImageURL.FindStringSubmatch(value); match != nil {
		return &match[1]
	}
	lower := strings.ToLower(value)
	if strings.HasPrefix(lower, "http://") || strings.HasPrefix(lower, "https://") || tmdbImagePath.MatchString(value) {
		return &value
	}
	return nil
}

// PosterLookup lit l'affiche d'un titre chez TMDB, "" quand il n'en a pas.
type PosterLookup func(mediaType string, tmdbID int) (string, error)

// La liste est relue toutes les cinq secondes : une affiche trouvée se garde
// une semaine, un titre qui n'en a pas (ou que TMDB n'a pas rendu) ne se
// redemande pas avant une heure, et les appels vont quelques-uns à la fois.
const (
	posterKeep      = 7 * 24 * time.Hour
	posterRetry     = time.Hour
	posterCacheMax  = 4000
	posterFanOut    = 3
	posterMaxQueued = 300
)

type posterTitle struct {
	mediaType string
	tmdbID    int
}

func (t posterTitle) key() string { return AvailabilityKey(t.mediaType, t.tmdbID) }

// Posters complète les affiches manquantes sans jamais faire attendre : il
// rend ce qu'il sait déjà, met le reste en file, et la lecture suivante l'a.
// Un *Posters nil ne complète rien.
type Posters struct {
	lookup PosterLookup
	found  *ttlcache.Cache[string]
	absent *ttlcache.Cache[bool]

	mu      sync.Mutex
	pending map[string]bool // en file ou en cours
	queue   []posterTitle
	workers int
}

// NewPosters crée le complément, lu par lookup.
func NewPosters(lookup PosterLookup) *Posters {
	return &Posters{
		lookup:  lookup,
		found:   ttlcache.New[string](posterKeep, posterCacheMax),
		absent:  ttlcache.New[bool](posterRetry, posterCacheMax),
		pending: map[string]bool{},
	}
}

// Complete pose les affiches connues sur les lots qui n'en ont pas.
func (p *Posters) Complete(lots []Lot) {
	for i := range lots {
		lots[i].PosterPath = p.of(lots[i].PosterPath, lots[i].MediaType, lots[i].TMDBID)
	}
}

// CompleteFeed fait de même pour le flux des nouvelles demandes.
func (p *Posters) CompleteFeed(entries []FeedEntry) {
	for i := range entries {
		entries[i].PosterPath = p.of(entries[i].PosterPath, entries[i].MediaType, entries[i].TMDBID)
	}
}

func (p *Posters) of(poster *string, mediaType string, tmdbID int) *string {
	if poster != nil || p == nil || tmdbID <= 0 || (mediaType != "movie" && mediaType != "tv") {
		return poster
	}
	title := posterTitle{mediaType, tmdbID}
	if known, ok := p.found.Get(title.key()); ok {
		return &known
	}
	if _, ok := p.absent.Get(title.key()); !ok {
		p.enqueue(title)
	}
	return nil
}

func (p *Posters) enqueue(title posterTitle) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.pending[title.key()] || len(p.queue) >= posterMaxQueued {
		return
	}
	p.pending[title.key()] = true
	p.queue = append(p.queue, title)
	if p.workers < posterFanOut {
		p.workers++
		go safego.Run("mediahub/posters.go", p.drain)
	}
}

// drain vide la file et s'arrête. La fin se décide sous le verrou : un titre
// ajouté au même instant trouve soit une place libre, soit un lecteur qui
// repassera par next.
func (p *Posters) drain() {
	for {
		title, ok := p.next()
		if !ok {
			return
		}
		p.fill(title)
	}
}

func (p *Posters) next() (posterTitle, bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.queue) == 0 {
		p.workers--
		return posterTitle{}, false
	}
	title := p.queue[0]
	p.queue = p.queue[1:]
	return title, true
}

func (p *Posters) fill(title posterTitle) {
	// Une panique dans un titre ne doit pas emporter le lecteur : sa place
	// resterait prise jusqu'au redémarrage.
	defer safego.Recover("mediahub/posters.go: " + title.key())
	found := false
	defer func() {
		if !found {
			p.absent.Put(title.key(), true)
		}
		p.mu.Lock()
		delete(p.pending, title.key())
		p.mu.Unlock()
	}()
	raw, err := p.lookup(title.mediaType, title.tmdbID)
	if err != nil {
		log.Printf("mediahub: affiche de %s: %v", title.key(), err)
		return
	}
	if poster := usablePoster(&raw); poster != nil {
		found = true
		p.found.Put(title.key(), *poster)
	}
}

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
//
// La même lecture donne la date de sortie du titre, posée sur les demandes
// encore en route : un film ou une série pas encore sortis disent quand ils
// sortent, quel que soit le compagnon (MediaHub avec sorraa n'en donne pas).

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

// TitleFacts est ce que TMDB dit d'un titre pour une liste de demandes : son
// affiche, son image paysage et sa date de sortie (AAAA-MM-JJ), "" pour ce
// qu'il n'a pas.
type TitleFacts struct {
	Poster      string
	Backdrop    string
	ReleaseDate string
}

// PosterLookup lit l'affiche et la date de sortie d'un titre chez TMDB.
type PosterLookup func(mediaType string, tmdbID int) (TitleFacts, error)

// La liste est relue toutes les cinq secondes : ce qui est trouvé se garde un
// jour (une date de sortie annoncée entre-temps arrive le lendemain), un
// titre dont TMDB ne dit rien (ou qu'il n'a pas rendu) ne se redemande pas
// avant une heure, et les appels vont quelques-uns à la fois.
const (
	posterKeep      = 24 * time.Hour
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
	found  *ttlcache.Cache[TitleFacts]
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
		found:   ttlcache.New[TitleFacts](posterKeep, posterCacheMax),
		absent:  ttlcache.New[bool](posterRetry, posterCacheMax),
		pending: map[string]bool{},
	}
}

// Complete pose les affiches connues sur les lots qui n'en ont pas, et la
// date de sortie sur ceux encore en route.
func (p *Posters) Complete(lots []Lot) {
	for i := range lots {
		lot := &lots[i]
		wantsDate := lot.ReleaseDate == "" && lot.InFlight()
		facts := p.of(lot.PosterPath == nil || wantsDate, lot.MediaType, lot.TMDBID)
		if lot.PosterPath == nil && facts.Poster != "" {
			poster := facts.Poster
			lot.PosterPath = &poster
		}
		if wantsDate {
			lot.ReleaseDate = facts.ReleaseDate
		}
	}
}

// CompleteFeed pose les affiches sur le flux des nouvelles demandes.
func (p *Posters) CompleteFeed(entries []FeedEntry) {
	for i := range entries {
		if entries[i].PosterPath != nil {
			continue
		}
		if poster := p.of(true, entries[i].MediaType, entries[i].TMDBID).Poster; poster != "" {
			entries[i].PosterPath = &poster
		}
	}
}

// Wait rend la première affiche utilisable parmi celles qu'on a déjà, ou va la
// lire chez TMDB et l'attend. Pour une notification : elle ne s'affiche qu'une
// fois, sans lecture suivante pour la compléter.
func (p *Posters) Wait(mediaType string, tmdbID int, known ...*string) *string {
	for _, raw := range known {
		if poster := usablePoster(raw); poster != nil {
			return poster
		}
	}
	if poster := p.wait(mediaType, tmdbID).Poster; poster != "" {
		return &poster
	}
	return nil
}

// WaitBackdrop rend l'image paysage du titre, que la carte de l'iPhone montre ;
// known, celle qu'on a déjà. Aucun compagnon ne la donne.
func (p *Posters) WaitBackdrop(mediaType string, tmdbID int, known *string) *string {
	if known != nil {
		return known
	}
	if backdrop := p.wait(mediaType, tmdbID).Backdrop; backdrop != "" {
		return &backdrop
	}
	return nil
}

// wait rend ce que TMDB dit du titre, en allant le lire s'il le faut.
func (p *Posters) wait(mediaType string, tmdbID int) TitleFacts {
	if p == nil || tmdbID <= 0 || (mediaType != "movie" && mediaType != "tv") {
		return TitleFacts{}
	}
	title := posterTitle{mediaType, tmdbID}
	facts, ok := p.found.Get(title.key())
	if !ok {
		if _, absent := p.absent.Get(title.key()); absent {
			return TitleFacts{}
		}
		p.fill(title)
		facts, _ = p.found.Get(title.key())
	}
	return facts
}

// of rend ce qu'on sait déjà du titre et, quand needed le demande, met en
// file ce qu'on n'en sait pas encore.
func (p *Posters) of(needed bool, mediaType string, tmdbID int) TitleFacts {
	if !needed || p == nil || tmdbID <= 0 || (mediaType != "movie" && mediaType != "tv") {
		return TitleFacts{}
	}
	title := posterTitle{mediaType, tmdbID}
	if known, ok := p.found.Get(title.key()); ok {
		return known
	}
	if _, ok := p.absent.Get(title.key()); !ok {
		p.enqueue(title)
	}
	return TitleFacts{}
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
	facts := TitleFacts{ReleaseDate: strings.TrimSpace(raw.ReleaseDate)}
	if poster := usablePoster(&raw.Poster); poster != nil {
		facts.Poster = *poster
	}
	if backdrop := usablePoster(&raw.Backdrop); backdrop != nil {
		facts.Backdrop = *backdrop
	}
	if facts != (TitleFacts{}) {
		found = true
		p.found.Put(title.key(), facts)
	}
}

// Package releasedl va chercher les installeurs de l'app dans la GitHub Release
// qui porte la version du serveur (ADR-0062).
//
// L'image Docker n'embarque plus les APK, DMG et EXE : ils pesaient plus du
// tiers de son poids. Le serveur sait quelle version il est (buildinfo) et la
// Release `v<version>` porte les installeurs construits avec lui, donc c'est
// celle-là qu'il propose — ni la dernière publiée, ni une plus ancienne : une
// app et un serveur de la même version se parlent sans surprise.
//
// Une image construite par server.yml n'a pas de Release à elle. Depuis
// `master`, elle propose la dernière version stable ; depuis une autre branche,
// l'installeur le plus récent de chaque plateforme, préversions comprises
// (Config.Prereleases).
//
// Tout passe par le disque : la liste de la Release est gardée dans un fichier,
// chaque installeur est téléchargé une fois à la première demande puis resservi
// depuis le cache. Un serveur qui perd Internet continue donc de proposer ce
// qu'il a déjà vu.
package releasedl

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"project-player/server/httpx"
	"project-player/server/safego"
)

// DefaultRepo est le dépôt dont les Releases portent les installeurs.
const DefaultRepo = "Tsuky44/onyx"

const (
	defaultAPI = "https://api.github.com"
	// La liste d'une Release ne change plus une fois publiée ; l'API non
	// authentifiée de GitHub, elle, est limitée à 60 requêtes par heure et par
	// adresse.
	listingTTL = 15 * time.Minute
	// Après un échec, on ne réessaie pas à chaque requête : un serveur sans
	// Internet attendrait la fin du délai à chaque affichage de la liste.
	retryDelay     = time.Minute
	listingTimeout = 10 * time.Second
	// Un installeur dont GitHub n'envoie plus rien pendant ce délai est
	// abandonné. Pas d'échéance globale : 150 Mo sur un lien lent prennent du
	// temps, mais un transfert figé ne doit pas bloquer pour toujours ceux qui
	// l'attendent.
	downloadIdle = time.Minute
)

// Asset est un fichier de la Release.
type Asset struct {
	Name      string    `json:"name"`
	Size      int64     `json:"size"`
	UpdatedAt time.Time `json:"updated_at"`
	URL       string    `json:"browser_download_url"`

	// Tag est la Release d'où vient le fichier : le dossier de son cache. GitHub
	// ne l'envoie pas ; il est gardé dans la liste du disque, parce que les
	// installeurs d'un serveur de test viennent de plusieurs Releases.
	Tag string `json:"tag,omitempty"`
}

type release struct {
	Tag    string  `json:"tag_name"`
	Assets []Asset `json:"assets"`
}

// Config décrit une Source. Seuls Version et CacheDir sont obligatoires.
type Config struct {
	// Version est celle du serveur (buildinfo.Version).
	Version string
	// Repo vaut DefaultRepo quand il est vide.
	Repo string
	// APIBase vaut l'API de GitHub quand elle est vide ; les tests y mettent
	// leur propre serveur.
	APIBase  string
	CacheDir string
	// Prereleases fait proposer aussi les préversions à un serveur qui n'a pas
	// de Release à lui : buildinfo.TestImage(). Sans effet sur une version
	// `X.Y.Z`, qui a la sienne.
	Prereleases bool
	// Prefetch désigne les fichiers à télécharger dès que la liste est lue,
	// sans attendre qu'on les demande : ceux que les apps installées réclament
	// toutes ensemble à chaque nouvelle version. Nil : aucun.
	Prefetch func(name string) bool
}

// Source rend les installeurs de la Release du serveur. La valeur nil est une
// Source désactivée : elle ne propose rien.
type Source struct {
	version     string
	repo        string
	apiBase     string
	cacheDir    string
	prereleases bool
	prefetch    func(name string) bool

	mu         sync.Mutex
	current    *release
	freshUntil time.Time
	retryAt    time.Time
	// loaded : la liste du disque a été lue. refreshing : la lecture de GitHub
	// en cours, nil sinon.
	loaded     bool
	refreshing chan struct{}
	// jobs : les téléchargements d'installeurs en cours, par Release et nom.
	jobs map[string]*job
}

// job est le téléchargement d'un installeur. Il appartient à la Source, pas à
// la requête qui l'a lancé : un client qui abandonne (délai de l'app, d'un
// reverse proxy) ne l'annule pas, et celui qui réessaie le rejoint au lieu de
// tout reprendre de zéro.
type job struct {
	done chan struct{}
	path string
	err  error
}

// New prépare une Source. Elle ne touche pas au réseau avant la première
// demande.
func New(cfg Config) *Source {
	repo := cfg.Repo
	if repo == "" {
		repo = DefaultRepo
	}
	api := strings.TrimRight(cfg.APIBase, "/")
	if api == "" {
		api = defaultAPI
	}
	return &Source{
		version:     strings.TrimPrefix(strings.TrimSpace(cfg.Version), "v"),
		repo:        repo,
		apiBase:     api,
		cacheDir:    cfg.CacheDir,
		prereleases: cfg.Prereleases,
		prefetch:    cfg.Prefetch,
		jobs:        map[string]*job{},
	}
}

var exactVersion = regexp.MustCompile(`^\d+\.\d+\.\d+$`)

// endpoint dit quelle Release demander. Une version `X.Y.Z` a sa Release
// `vX.Y.Z`. Une image de développement (`dev`, `main-<sha>`) n'en a pas : elle
// prend la dernière stable, la seule que `latest` connaisse, ou toutes quand
// elle suit les préversions.
func (s *Source) endpoint() (path, key string) {
	base := "/repos/" + s.repo + "/releases"
	switch {
	case exactVersion.MatchString(s.version):
		tag := "v" + s.version
		return base + "/tags/" + tag, tag
	case s.prereleases:
		return base + "?per_page=" + prereleasesPage, keyPrereleases
	default:
		return base + "/latest", "latest"
	}
}

// keyPrereleases nomme la liste gardée d'un serveur qui suit les préversions.
const keyPrereleases = "prereleases"

var errUnavailable = errors.New("la Release n'est pas joignable")

// Assets liste les fichiers de la Release du serveur, ou rien quand elle est
// introuvable et qu'aucune liste n'a jamais été gardée.
func (s *Source) Assets(ctx context.Context) []Asset {
	if s == nil {
		return nil
	}
	rel, err := s.release(ctx)
	if err != nil {
		return nil
	}
	return rel.Assets
}

// Find retrouve un fichier de la Release par son nom. Le nom doit figurer dans
// la liste : c'est ce qui borne ce que le serveur accepte de télécharger.
func (s *Source) Find(ctx context.Context, name string) (Asset, bool) {
	for _, a := range s.Assets(ctx) {
		if a.Name == name {
			return a, true
		}
	}
	return Asset{}, false
}

// Warm lance la lecture de la liste dès le démarrage, en fond : la première
// ouverture de « Applications » ou la première recherche de mise à jour la
// trouve prête au lieu d'attendre GitHub.
func (s *Source) Warm() {
	if s == nil {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.loadListingLocked()
	s.refreshLocked()
}

// release rend la liste sans jamais attendre GitHub quand une liste est déjà
// connue (mémoire ou disque) : une liste périmée est servie telle quelle et
// rafraîchie en fond. Une requête attendait jusqu'à 10 s la réponse de l'API à
// chaque fin de TTL, et après chaque redémarrage — c'était le long temps mort
// avant la mise à jour. Seul un serveur qui n'a jamais vu la liste attend.
func (s *Source) release(ctx context.Context) (*release, error) {
	s.mu.Lock()
	s.loadListingLocked()
	now := time.Now()
	if s.current != nil {
		rel := s.current
		if !now.Before(s.freshUntil) {
			s.refreshLocked()
		}
		s.mu.Unlock()
		return rel, nil
	}
	if now.Before(s.retryAt) {
		s.mu.Unlock()
		return nil, errUnavailable
	}
	done := s.refreshLocked()
	s.mu.Unlock()

	select {
	case <-done:
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.current == nil {
		return nil, errUnavailable
	}
	return s.current, nil
}

// loadListingLocked reprend la liste gardée sur le disque, une fois. Elle est
// marquée périmée : elle sert tout de suite, et la première demande la fait
// relire.
func (s *Source) loadListingLocked() {
	if s.loaded {
		return
	}
	s.loaded = true
	if s.current == nil {
		s.current = s.readListing()
	}
}

// refreshLocked démarre une lecture de la liste si aucune n'est en cours, et
// rend le canal fermé à sa fin. Deux demandes simultanées n'en font qu'une.
func (s *Source) refreshLocked() <-chan struct{} {
	if s.refreshing != nil {
		return s.refreshing
	}
	done := make(chan struct{})
	s.refreshing = done
	go safego.Run("releasedl.refresh", func() { s.refresh(done) })
	return done
}

func (s *Source) refresh(done chan struct{}) {
	defer close(done)
	// Même après une panique (rattrapée par safego.Run) : sinon plus aucune
	// lecture ne repartirait.
	defer func() {
		s.mu.Lock()
		s.refreshing = nil
		s.mu.Unlock()
	}()

	// Détachée de la requête : un client qui raccroche n'annule pas la lecture
	// dont les suivants profiteront.
	rel, err := s.fetch(context.Background())

	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	if err != nil {
		log.Printf("releasedl: liste de la Release %s indisponible: %v", s.version, err)
		if s.current == nil {
			s.retryAt = now.Add(retryDelay)
		} else {
			// On resert la dernière liste connue, et on réessaie dans une minute.
			s.freshUntil = now.Add(retryDelay)
		}
		return
	}
	s.current = rel
	s.freshUntil = now.Add(listingTTL)
	s.writeListing(rel)
	s.prune(rel)
	s.prefetchLocked(rel)
}

// prefetchLocked lance le téléchargement des installeurs que Config.Prefetch
// désigne et qui ne sont pas encore sur le disque. Sans lui, la première app à
// se mettre à jour après une nouvelle version attendait que le serveur ait tiré
// 150 Mo de GitHub avant de recevoir un seul octet — et le perdait si elle
// raccrochait avant.
func (s *Source) prefetchLocked(rel *release) {
	if s.prefetch == nil {
		return
	}
	for _, a := range rel.Assets {
		if !s.prefetch(a.Name) {
			continue
		}
		if _, cached := s.Cached(a); cached {
			continue
		}
		s.startLocked(a)
	}
}

func (s *Source) fetch(ctx context.Context) (*release, error) {
	path, key := s.endpoint()
	ctx, cancel := context.WithTimeout(ctx, listingTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.apiBase+path, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	resp, err := httpx.Standard.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("GitHub a répondu %s", resp.Status)
	}

	body := json.NewDecoder(io.LimitReader(resp.Body, 4<<20))
	if key == keyPrereleases {
		var releases []release
		if err := body.Decode(&releases); err != nil {
			return nil, fmt.Errorf("liste illisible: %w", err)
		}
		return newestInstallers(releases)
	}
	var rel release
	if err := body.Decode(&rel); err != nil {
		return nil, fmt.Errorf("liste illisible: %w", err)
	}
	if rel.Tag == "" {
		return nil, errors.New("Release sans tag")
	}
	tagAssets(&rel)
	return &rel, nil
}

// tagAssets range sous le tag de la Release les fichiers qui n'en ont pas : ceux
// que GitHub vient de rendre, et ceux d'une liste gardée par un serveur d'avant.
func tagAssets(rel *release) {
	for i := range rel.Assets {
		if rel.Assets[i].Tag == "" {
			rel.Assets[i].Tag = rel.Tag
		}
	}
}

func (s *Source) listingPath() string {
	_, key := s.endpoint()
	return filepath.Join(s.cacheDir, "listing-"+key+".json")
}

func (s *Source) writeListing(rel *release) {
	raw, err := json.Marshal(rel)
	if err != nil {
		return
	}
	if err := os.MkdirAll(s.cacheDir, 0o755); err != nil {
		log.Printf("releasedl: cache %s: %v", s.cacheDir, err)
		return
	}
	// Écrit puis renommé : un arrêt en plein écrit ne laisse pas une liste
	// tronquée que le démarrage suivant prendrait pour la bonne.
	tmp := s.listingPath() + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o644); err != nil {
		log.Printf("releasedl: écriture de la liste: %v", err)
		return
	}
	if err := os.Rename(tmp, s.listingPath()); err != nil {
		log.Printf("releasedl: écriture de la liste: %v", err)
		os.Remove(tmp)
	}
}

func (s *Source) readListing() *release {
	raw, err := os.ReadFile(s.listingPath())
	if err != nil {
		return nil // pas de liste gardée : rien à resservir
	}
	var rel release
	if json.Unmarshal(raw, &rel) != nil || rel.Tag == "" {
		return nil
	}
	tagAssets(&rel)
	return &rel
}

// prune supprime les installeurs que rel ne propose plus : une mise à jour du
// serveur ne doit pas laisser les anciens remplir le disque.
//
// Fichier par fichier, et pas seulement par dossier : un serveur de test garde
// le dossier d'une Release tant qu'une seule plateforme en vient encore, avec
// les 300 Mo des autres.
func (s *Source) prune(rel *release) {
	dirs, err := os.ReadDir(s.cacheDir)
	if err != nil {
		return // pas de cache encore : rien à nettoyer
	}
	kept := map[string]bool{}
	for _, a := range rel.Assets {
		path := s.path(a)
		kept[path], kept[filepath.Dir(path)] = true, true
	}
	remove := func(path string) {
		if err := os.RemoveAll(path); err != nil {
			log.Printf("releasedl: nettoyage de %s: %v", filepath.Base(path), err)
		}
	}
	for _, d := range dirs {
		if !d.IsDir() {
			continue // les listes gardées
		}
		dir := filepath.Join(s.cacheDir, d.Name())
		if !kept[dir] {
			remove(dir)
			continue
		}
		files, err := os.ReadDir(dir)
		if err != nil {
			log.Printf("releasedl: nettoyage de %s: %v", d.Name(), err)
			continue
		}
		for _, f := range files {
			path := filepath.Join(dir, f.Name())
			// Un téléchargement en cours n'a pas encore son vrai nom.
			if kept[path] || strings.HasPrefix(f.Name(), partialPrefix) {
				continue
			}
			remove(path)
		}
	}
}

func (s *Source) path(a Asset) string {
	return filepath.Join(s.cacheDir, filepath.Base(a.Tag), filepath.Base(a.Name))
}

// partialPrefix commence le nom d'un installeur en cours de téléchargement.
const partialPrefix = ".download-"

// Cached rend le chemin du fichier quand il est déjà sur le disque, entier.
func (s *Source) Cached(a Asset) (string, bool) {
	if s == nil {
		return "", false
	}
	path := s.path(a)
	info, err := os.Stat(path)
	if err != nil || info.IsDir() || (a.Size > 0 && info.Size() != a.Size) {
		return "", false
	}
	return path, true
}

// Ensure rend le chemin local du fichier, en le téléchargeant si besoin. Deux
// demandes simultanées du même fichier n'en font qu'un téléchargement, et
// celui-ci continue quand ctx est annulé : seule l'attente de cet appelant
// s'arrête.
func (s *Source) Ensure(ctx context.Context, a Asset) (string, error) {
	if s == nil {
		return "", errors.New("installeurs de la Release désactivés")
	}
	if path, ok := s.Cached(a); ok {
		return path, nil
	}
	s.mu.Lock()
	j := s.startLocked(a)
	s.mu.Unlock()

	select {
	case <-j.done:
		return j.path, j.err
	case <-ctx.Done():
		return "", ctx.Err()
	}
}

// startLocked rend le téléchargement en cours de a, ou en lance un.
func (s *Source) startLocked(a Asset) *job {
	key := a.Tag + "/" + a.Name
	if j, ok := s.jobs[key]; ok {
		return j
	}
	j := &job{
		done: make(chan struct{}),
		// Écrasée à la fin ; reste si fetchAsset panique.
		err: fmt.Errorf("téléchargement de %s interrompu", a.Name),
	}
	s.jobs[key] = j
	go safego.Run("releasedl.download", func() {
		defer func() {
			s.mu.Lock()
			delete(s.jobs, key)
			s.mu.Unlock()
			close(j.done)
		}()
		j.path, j.err = s.fetchAsset(a)
		if j.err != nil {
			log.Printf("releasedl: %v", j.err)
		}
	})
	return j
}

// fetchAsset télécharge a dans le cache, sauf s'il y est déjà.
func (s *Source) fetchAsset(a Asset) (string, error) {
	if path, ok := s.Cached(a); ok {
		return path, nil
	}

	final := s.path(a)
	dir := filepath.Dir(final)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("dossier du cache: %w", err)
	}
	// `.tmp` : ni l'extension d'un installeur, ni un nom que Cached reconnaît,
	// donc un téléchargement coupé ne passe jamais pour le fichier entier.
	tmp, err := os.CreateTemp(dir, partialPrefix+"*.tmp")
	if err != nil {
		return "", fmt.Errorf("fichier temporaire: %w", err)
	}
	defer os.Remove(tmp.Name()) // sans effet une fois renommé

	if err := s.download(a, tmp); err != nil {
		tmp.Close()
		return "", err
	}
	if err := tmp.Close(); err != nil {
		return "", fmt.Errorf("écriture de %s: %w", a.Name, err)
	}
	if err := os.Chmod(tmp.Name(), 0o644); err != nil {
		log.Printf("releasedl: chmod %s: %v", a.Name, err)
	}
	if err := os.Rename(tmp.Name(), final); err != nil {
		return "", fmt.Errorf("mise en place de %s: %w", a.Name, err)
	}
	return final, nil
}

func (s *Source) download(a Asset, dst io.Writer) error {
	// Détaché de toute requête (voir job) ; c'est le silence de GitHub, pas la
	// durée totale, qui l'arrête.
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	idle := time.AfterFunc(downloadIdle, cancel)
	defer idle.Stop()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.URL, nil)
	if err != nil {
		return err
	}
	resp, err := httpx.Download.Do(req)
	if err != nil {
		return fmt.Errorf("téléchargement de %s: %w", a.Name, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("téléchargement de %s: GitHub a répondu %s", a.Name, resp.Status)
	}
	written, err := io.Copy(dst, idleReader{resp.Body, idle})
	if err != nil {
		return fmt.Errorf("téléchargement de %s: %w", a.Name, err)
	}
	if a.Size > 0 && written != a.Size {
		return fmt.Errorf("téléchargement de %s: %d octets reçus sur %d", a.Name, written, a.Size)
	}
	return nil
}

// idleReader relance le minuteur d'inactivité à chaque octet reçu.
type idleReader struct {
	r     io.Reader
	timer *time.Timer
}

func (i idleReader) Read(p []byte) (int, error) {
	n, err := i.r.Read(p)
	if n > 0 {
		i.timer.Reset(downloadIdle)
	}
	return n, err
}

package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"sync"

	"project-player/server/config"
	"project-player/server/httpx"
	"project-player/server/indexer"
	"project-player/server/mediahub"
	"project-player/server/models"
	"project-player/server/safego"
	"project-player/server/tmdb"

	"github.com/julienschmidt/httprouter"
)

func tmdbRequestAPIKey() string {
	return config.TMDBAPIKey()
}

type tmdbCatalogRow struct {
	ID           int     `json:"id"`
	MediaType    string  `json:"media_type"`
	Title        string  `json:"title"`
	Name         string  `json:"name"`
	Overview     string  `json:"overview"`
	PosterPath   *string `json:"poster_path"`
	BackdropPath *string `json:"backdrop_path"`
	ReleaseDate  string  `json:"release_date"`
	FirstAirDate string  `json:"first_air_date"`
	VoteAverage  float64 `json:"vote_average"`
	// Pour ranger une recherche par pertinence (request_search_rank.go).
	OriginalTitle string  `json:"original_title"`
	OriginalName  string  `json:"original_name"`
	Popularity    float64 `json:"popularity"`
	VoteCount     int     `json:"vote_count"`
}

type tmdbCatalogResponse struct {
	Page       int              `json:"page"`
	TotalPages int              `json:"total_pages"`
	Results    []tmdbCatalogRow `json:"results"`
}

func fetchTMDBCatalogPage(client *http.Client, tmdbURL string, raw interface{}) error {
	resp, err := tmdb.Get(client, tmdbURL)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("tmdb status %d", resp.StatusCode)
	}
	return json.NewDecoder(resp.Body).Decode(raw)
}

func sortDiscoverResults(results []tmdbCatalogRow, sortBy string) {
	field, desc := "popularity", true
	if parts := strings.Split(sortBy, "."); len(parts) == 2 {
		field = parts[0]
		desc = parts[1] == "desc"
	}
	less := func(i, j int) bool {
		a, b := results[i], results[j]
		switch field {
		case "vote_average":
			if desc {
				return a.VoteAverage > b.VoteAverage
			}
			return a.VoteAverage < b.VoteAverage
		case "release_date", "primary_release_date":
			da := a.ReleaseDate
			if da == "" {
				da = a.FirstAirDate
			}
			db := b.ReleaseDate
			if db == "" {
				db = b.FirstAirDate
			}
			if desc {
				return da > db
			}
			return da < db
		default:
			if desc {
				return a.VoteAverage > b.VoteAverage
			}
			return a.VoteAverage < b.VoteAverage
		}
	}
	for i := 0; i < len(results); i++ {
		for j := i + 1; j < len(results); j++ {
			if less(j, i) {
				results[i], results[j] = results[j], results[i]
			}
		}
	}
}

// TmdbRequestCatalog handles GET /api/requests/catalog.
// It fetches trending media or search results directly from TMDB.
func TmdbRequestCatalog(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	w.Header().Set("Content-Type", "application/json")

	apiKey := tmdbRequestAPIKey()
	if apiKey == "" {
		writeJSONError(w, http.StatusServiceUnavailable, "Clé d’API TMDB non configurée")
		return
	}

	pageStr := r.URL.Query().Get("page")
	page, _ := strconv.Atoi(pageStr)
	if page < 1 {
		page = 1
	}

	mediaType := r.URL.Query().Get("type")
	query := strings.TrimSpace(r.URL.Query().Get("query"))
	discover := parseDiscoverFilters(r.URL.Query())

	lang := languageOf(r).tmdbLocale()
	client := httpx.Catalog

	var raw tmdbCatalogResponse

	var err error
	if query != "" {
		raw, err = searchCatalog(client, mediaType, lang, page, query)
	} else if discover.active() {
		if mediaType == "movie" || mediaType == "tv" {
			raw, err = cachedTMDBCatalogPage(client, discoverURL(mediaType, lang, page, discover))
		} else {
			raw, err = fetchTMDBDiscoverMixed(client, lang, page, discover)
		}
	} else {
		var tmdbURL string
		if mediaType == "movie" {
			tmdbURL = fmt.Sprintf("/trending/movie/week?language=%s&page=%d", lang, page)
		} else if mediaType == "tv" {
			tmdbURL = fmt.Sprintf("/trending/tv/week?language=%s&page=%d", lang, page)
		} else {
			tmdbURL = fmt.Sprintf("/trending/all/week?language=%s&page=%d", lang, page)
		}
		raw, err = cachedTMDBCatalogPage(client, tmdbURL)
	}

	if err != nil {
		writeJSONError(w, statusDependencyFailed, "La requête TMDB a échoué")
		return
	}

	results := make([]catalogItem, 0, len(raw.Results))
	for _, item := range raw.Results {
		mt := item.MediaType
		if mt == "" {
			if mediaType == "movie" {
				mt = "movie"
			} else if mediaType == "tv" {
				mt = "tv"
			}
		}
		if mt != "movie" && mt != "tv" {
			continue
		}
		title := item.Title
		if title == "" {
			title = item.Name
		}
		releaseDate := item.ReleaseDate
		if releaseDate == "" {
			releaseDate = item.FirstAirDate
		}
		results = append(results, catalogItem{
			ID:           item.ID,
			MediaType:    mt,
			Title:        title,
			Overview:     item.Overview,
			PosterPath:   item.PosterPath,
			BackdropPath: item.BackdropPath,
			ReleaseDate:  releaseDate,
			Rating:       item.VoteAverage,
			Status:       "unknown",
		})
	}

	enrichCatalogAvailability(results)

	json.NewEncoder(w).Encode(requestCatalogResponse{
		Page:       raw.Page,
		TotalPages: raw.TotalPages,
		Results:    results,
	})
}

// enrichCatalogAvailability fills MediaHub availability status on catalog items
// (same green/purple/yellow dots as MediaHub MediaCardStatus). Une page entière
// en un appel quand le compagnon le permet (ADR-0072), sinon un appel par
// carte. La bibliothèque a le dernier mot sur ce qu'il ignore (ADR-0084).
func enrichCatalogAvailability(items []catalogItem) {
	if len(items) == 0 {
		return
	}
	enrichFromMediaHub(items)
	applyLibraryPresence(items)
}

func enrichFromMediaHub(items []catalogItem) {
	if !mediaHubClient(mediaHubHTTPClient).Configured() {
		return
	}

	batch := make([]mediahub.BatchItem, len(items))
	for i, item := range items {
		batch[i] = mediahub.BatchItem{TMDBID: item.ID, MediaType: item.MediaType}
	}
	if statuses, supported := fetchMediaHubAvailabilityBatch(batch, mediaHubHTTPClient); supported {
		for i := range items {
			if status, ok := statuses[availabilityKey(items[i].MediaType, items[i].ID)]; ok {
				items[i].Status = status.Status
				items[i].requestState = status.RequestState
			}
		}
		return
	}

	var wg sync.WaitGroup
	sem := make(chan struct{}, 8)
	for i := range items {
		wg.Add(1)
		go func(i int) {
			defer safego.Recover("handlers/tmdb_requests.go:234")
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			if av := fetchMediaHubAvailability(items[i].ID, items[i].MediaType, mediaHubHTTPClient); av != nil && av.Status != "" {
				items[i].Status = av.Status
				items[i].requestState = av.RequestState
			}
		}(i)
	}
	wg.Wait()
}

// catalogItem is shared by TmdbRequestCatalog and enrichCatalogAvailability.
type catalogItem struct {
	ID           int     `json:"id"`
	MediaType    string  `json:"mediaType"`
	Title        string  `json:"title"`
	Overview     string  `json:"overview"`
	PosterPath   *string `json:"posterPath"`
	BackdropPath *string `json:"backdropPath"`
	ReleaseDate  string  `json:"releaseDate"`
	Rating       float64 `json:"rating"`
	Status       string  `json:"status"`

	// requestState : Status ne vient que d'une demande (library_presence.go).
	requestState mediahub.RequestState
}

// TmdbRequestDetails handles GET /api/requests/media/:id.
// It fetches rich media details directly from TMDB via the existing indexer.
func TmdbRequestDetails(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	w.Header().Set("Content-Type", "application/json")

	apiKey := tmdbRequestAPIKey()
	if apiKey == "" {
		writeJSONError(w, http.StatusServiceUnavailable, "Clé d’API TMDB non configurée")
		return
	}

	tmdbID, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || tmdbID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return
	}

	rawType := r.URL.Query().Get("type")
	var mediaType models.MediaType
	if rawType == "tv" {
		mediaType = models.TypeShow
	} else if rawType == "movie" {
		mediaType = models.TypeMovie
	} else {
		writeJSONError(w, http.StatusBadRequest, "Paramètre « type » manquant ou invalide")
		return
	}

	details := indexer.FetchMediaCatalogDetails(tmdbID, mediaType, languageOf(r).code)
	if details == nil {
		writeJSONError(w, http.StatusNotFound, "Média introuvable sur TMDB")
		return
	}

	type seasonInfo struct {
		Number       int    `json:"number"`
		Name         string `json:"name"`
		EpisodeCount int    `json:"episodeCount"`
		PosterPath   string `json:"posterPath,omitempty"`
		AirDate      string `json:"airDate,omitempty"`
		Overview     string `json:"overview,omitempty"`
		Status       string `json:"status"`

		// AvailableEpisodes : les épisodes que la bibliothèque détient, pour
		// dire combien il en reste à venir.
		AvailableEpisodes int `json:"availableEpisodes,omitempty"`

		// WatchedEpisodes : ceux que le compte a finis (watchedRequestEpisodes).
		WatchedEpisodes int `json:"watchedEpisodes,omitempty"`

		// Requested : MediaHub suit déjà la saison (demandée, en cours, en
		// partie là). Le statut final peut dire « partielle » sans que rien
		// reste à demander : une saison qui sort, dont les épisodes à venir
		// arrivent d'eux-mêmes.
		Requested bool `json:"requested,omitempty"`

		// Resendable : la saison est demandée mais n'est jamais partie chez le
		// gestionnaire ; la redemander l'y envoie.
		Resendable bool `json:"resendable,omitempty"`

		requestState mediahub.RequestState
	}

	// Fetch seasons for TV shows
	var seasons []seasonInfo
	var nextEpisodeAir *models.EpisodeAirRef
	var lastEpisodeAir *models.EpisodeAirRef
	if mediaType == models.TypeShow {
		lang := languageOf(r).tmdbLocale()
		client := httpx.Catalog
		url := fmt.Sprintf("/tv/%d?language=%s", tmdbID, lang)
		resp, err := tmdb.Get(client, url)
		if err == nil {
			defer resp.Body.Close()
			if resp.StatusCode == http.StatusOK {
				var tvResp struct {
					NextEpisodeToAir *struct {
						AirDate       string `json:"air_date"`
						EpisodeNumber int    `json:"episode_number"`
						SeasonNumber  int    `json:"season_number"`
					} `json:"next_episode_to_air"`
					LastEpisodeToAir *struct {
						AirDate       string `json:"air_date"`
						EpisodeNumber int    `json:"episode_number"`
						SeasonNumber  int    `json:"season_number"`
					} `json:"last_episode_to_air"`
					Seasons []struct {
						SeasonNumber int     `json:"season_number"`
						Name         string  `json:"name"`
						Overview     string  `json:"overview"`
						EpisodeCount int     `json:"episode_count"`
						PosterPath   *string `json:"poster_path"`
						AirDate      string  `json:"air_date"`
					} `json:"seasons"`
				}
				if json.NewDecoder(resp.Body).Decode(&tvResp) == nil {
					if tvResp.NextEpisodeToAir != nil && tvResp.NextEpisodeToAir.AirDate != "" {
						nextEpisodeAir = &models.EpisodeAirRef{
							AirDate:       tvResp.NextEpisodeToAir.AirDate,
							EpisodeNumber: tvResp.NextEpisodeToAir.EpisodeNumber,
							SeasonNumber:  tvResp.NextEpisodeToAir.SeasonNumber,
						}
					}
					if tvResp.LastEpisodeToAir != nil && tvResp.LastEpisodeToAir.AirDate != "" {
						lastEpisodeAir = &models.EpisodeAirRef{
							AirDate:       tvResp.LastEpisodeToAir.AirDate,
							EpisodeNumber: tvResp.LastEpisodeToAir.EpisodeNumber,
							SeasonNumber:  tvResp.LastEpisodeToAir.SeasonNumber,
						}
					}
					for _, s := range tvResp.Seasons {
						if s.SeasonNumber <= 0 {
							continue
						}
						poster := ""
						if s.PosterPath != nil {
							poster = *s.PosterPath
						}
						seasons = append(seasons, seasonInfo{
							Number:       s.SeasonNumber,
							Name:         s.Name,
							EpisodeCount: s.EpisodeCount,
							PosterPath:   poster,
							AirDate:      s.AirDate,
							Overview:     strings.TrimSpace(s.Overview),
							Status:       "unknown",
						})
					}
				}
			}
		}
	}

	type castMember struct {
		TMDBID     int    `json:"tmdbId"`
		Name       string `json:"name"`
		Character  string `json:"character"`
		ProfileURL string `json:"profileUrl,omitempty"`
	}

	cast := make([]castMember, 0, len(details.Cast))
	for _, c := range details.Cast {
		cast = append(cast, castMember{
			TMDBID:     c.TMDBID,
			Name:       c.Name,
			Character:  c.Character,
			ProfileURL: c.ProfileURL,
		})
	}

	mtStr := "movie"
	if mediaType == models.TypeShow {
		mtStr = "tv"
	}

	// Enrich with MediaHub/Sonarr availability (same logic as MediaHub badges).
	status := "unknown"
	var waiting *mediaHubWaiting
	var requestState mediahub.RequestState
	availability, companionUnreachable := titleAvailability(tmdbID, mtStr, mediaHubHTTPClient)
	if availability != nil {
		waiting = explainTitleWaiting(r, mtStr, tmdbID, availability.Waiting, availability.AwaitingRelease)
		requestState = availability.RequestState
		if availability.Status != "" {
			status = availability.Status
		}
		if mediaType == models.TypeShow && len(availability.Seasons) > 0 {
			byNumber := make(map[int]mediahub.SeasonAvailability, len(availability.Seasons))
			for _, s := range availability.Seasons {
				if s.Status == "" {
					continue
				}
				byNumber[s.SeasonNumber] = s
			}
			for i := range seasons {
				if s, ok := byNumber[seasons[i].Number]; ok {
					seasons[i].Status = s.Status
					seasons[i].Requested = hubFollowsSeason(s.Status)
					seasons[i].requestState = s.RequestState
				}
			}
		}
	}

	// Ce que la bibliothèque détient pèse plus qu'OnyxHub (ADR-0084).
	if mediaType == models.TypeShow {
		// nil : la base ne répond pas, les statuts d'OnyxHub restent.
		if heldEpisodes := heldShowSeasonEpisodes(tmdbID); heldEpisodes != nil {
			seasonStatuses := make([]string, len(seasons))
			for i := range seasons {
				heldCount := heldEpisodes[seasons[i].Number]
				hub := hubStatusBesideLibrary(seasons[i].Status, seasons[i].requestState, heldCount > 0)
				seasons[i].Status = seasonPresence(hub, heldCount, seasons[i].EpisodeCount)
				seasons[i].AvailableEpisodes = heldCount
				seasonStatuses[i] = seasons[i].Status
			}
			if len(heldEpisodes) > 0 {
				watched := watchedRequestEpisodes(tmdbID, userID)
				for i := range seasons {
					seasons[i].WatchedEpisodes = len(watched[seasons[i].Number])
				}
			}
			held := len(heldEpisodes) > 0
			status = showStatusFor(hubStatusBesideLibrary(status, requestState, held), held, seasonStatuses)
		}
	} else if held := libraryHeldTMDB([]catalogItem{{ID: tmdbID, MediaType: mtStr}}); held != nil {
		inLibrary := held[availabilityKey(mtStr, tmdbID)]
		status = withLibraryPresence(hubStatusBesideLibrary(status, requestState, inLibrary), inLibrary)
	}

	// Ce qui est là n'attend plus rien, même si la demande n'est jamais partie.
	for i := range seasons {
		seasons[i].Resendable = resendable(seasons[i].requestState, seasons[i].Status)
	}
	if requestState != "" && status == requestStatusAvailable {
		waiting = nil
	}

	json.NewEncoder(w).Encode(struct {
		ID               int                   `json:"id"`
		MediaType        string                `json:"mediaType"`
		Title            string                `json:"title"`
		OriginalTitle    string                `json:"originalTitle"`
		Tagline          string                `json:"tagline"`
		Overview         string                `json:"overview"`
		PosterPath       string                `json:"posterPath"`
		BackdropPath     string                `json:"backdropPath"`
		LogoPath         string                `json:"logoPath"`
		ReleaseDate      string                `json:"releaseDate"`
		Rating           float64               `json:"rating"`
		Runtime          int                   `json:"runtime"`
		Genres           []string              `json:"genres"`
		Studios          []string              `json:"studios"`
		Countries        []string              `json:"countries"`
		OriginalLanguage string                `json:"originalLanguage"`
		TMDBStatus       string                `json:"tmdbStatus"`
		Status           string                `json:"status"`
		Director         string                `json:"director"`
		Writers          []string              `json:"writers"`
		Editors          []string              `json:"editors"`
		Keywords         []string              `json:"keywords"`
		TrailerKey       string                `json:"trailerKey"`
		Budget           int64                 `json:"budget"`
		Revenue          int64                 `json:"revenue"`
		Cast             []castMember          `json:"cast"`
		Seasons          []seasonInfo          `json:"seasons"`
		NumberOfSeasons  int                   `json:"numberOfSeasons"`
		NumberOfEpisodes int                   `json:"numberOfEpisodes"`
		NextEpisodeToAir *models.EpisodeAirRef `json:"nextEpisodeToAir,omitempty"`
		LastEpisodeToAir *models.EpisodeAirRef `json:"lastEpisodeToAir,omitempty"`
		Recommendations  []requestRelatedItem  `json:"recommendations"`
		Similar          []requestRelatedItem  `json:"similar"`
		Waiting          *mediaHubWaiting      `json:"waiting,omitempty"`
		// Resendable : le titre est demandé mais n'est jamais parti chez le
		// gestionnaire ; la fiche propose alors de le redemander.
		Resendable bool `json:"resendable,omitempty"`
		// CompanionUnreachable : MediaHub est réglé mais n'a pas répondu ; le
		// statut ne dit alors que la bibliothèque, et l'app garde le sien.
		CompanionUnreachable bool `json:"companionUnreachable,omitempty"`
	}{
		CompanionUnreachable: companionUnreachable,
		Waiting:              waiting,
		Resendable:           resendable(requestState, status),
		ID:                   tmdbID,
		MediaType:            mtStr,
		Title:                details.Title,
		OriginalTitle:        details.OriginalTitle,
		Tagline:              details.Tagline,
		Overview:             details.Overview,
		PosterPath:           extractPath(details.PosterURL),
		BackdropPath:         extractPath(details.BackdropURL),
		LogoPath:             extractPath(details.LogoURL),
		ReleaseDate:          details.ReleaseDate,
		Rating:               details.VoteAverage,
		Runtime:              details.Runtime,
		Genres:               details.Genres,
		Studios:              details.Studios,
		Countries:            details.Countries,
		OriginalLanguage:     details.OriginalLang,
		TMDBStatus:           details.Status,
		Status:               status,
		Director:             details.Director,
		Writers:              details.Writers,
		Editors:              details.Editors,
		Keywords:             details.Keywords,
		TrailerKey:           details.TrailerKey,
		Budget:               details.Budget,
		Revenue:              details.Revenue,
		Cast:                 cast,
		Seasons:              seasons,
		NumberOfSeasons:      details.NumberOfSeasons,
		NumberOfEpisodes:     details.NumberOfEpisodes,
		NextEpisodeToAir:     nextEpisodeAir,
		LastEpisodeToAir:     lastEpisodeAir,
		Recommendations:      mapRelatedForRequest(details.Recommendations, mtStr),
		Similar:              mapRelatedForRequest(details.Similar, mtStr),
	})
}

// TmdbRequestSeasonEpisodes handles GET /api/requests/media/:id/seasons/:num/episodes.
// It returns TMDB episode metadata for a given TV season (lazy-loaded by the client).
func TmdbRequestSeasonEpisodes(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	w.Header().Set("Content-Type", "application/json")

	apiKey := tmdbRequestAPIKey()
	if apiKey == "" {
		writeJSONError(w, http.StatusServiceUnavailable, "Clé d’API TMDB non configurée")
		return
	}

	tmdbID, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || tmdbID <= 0 {
		writeJSONError(w, http.StatusBadRequest, "Identifiant de média invalide")
		return
	}
	seasonNum, err := strconv.Atoi(ps.ByName("num"))
	if err != nil || seasonNum < 0 {
		writeJSONError(w, http.StatusBadRequest, "Numéro de saison invalide")
		return
	}

	lang := languageOf(r).tmdbLocale()
	client := httpx.Catalog
	reqURL := fmt.Sprintf(
		"/tv/%d/season/%d?language=%s",
		tmdbID, seasonNum, lang,
	)
	resp, err := tmdb.Get(client, reqURL)
	if err != nil {
		writeJSONError(w, statusDependencyFailed, "Impossible de récupérer la saison sur TMDB")
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		writeJSONError(w, http.StatusNotFound, "Saison introuvable sur TMDB")
		return
	}
	if resp.StatusCode != http.StatusOK {
		writeJSONError(w, statusDependencyFailed, "TMDB a renvoyé une erreur")
		return
	}

	var tmdbResp struct {
		Episodes []struct {
			ID            int     `json:"id"`
			Name          string  `json:"name"`
			Overview      string  `json:"overview"`
			StillPath     *string `json:"still_path"`
			EpisodeNumber int     `json:"episode_number"`
			AirDate       string  `json:"air_date"`
			VoteAverage   float64 `json:"vote_average"`
			Runtime       *int    `json:"runtime"`
		} `json:"episodes"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&tmdbResp); err != nil {
		writeJSONError(w, statusDependencyFailed, "Réponse TMDB illisible")
		return
	}

	type episodeInfo struct {
		ID          int     `json:"id"`
		Number      int     `json:"number"`
		Name        string  `json:"name"`
		Overview    string  `json:"overview"`
		StillPath   string  `json:"stillPath,omitempty"`
		AirDate     string  `json:"airDate,omitempty"`
		Runtime     int     `json:"runtime,omitempty"`
		VoteAverage float64 `json:"rating"`
		// Watched : le compte a fini cet épisode dans la bibliothèque.
		Watched bool `json:"watched,omitempty"`
	}

	watched := watchedRequestEpisodes(tmdbID, userID)[seasonNum]
	episodes := make([]episodeInfo, 0, len(tmdbResp.Episodes))
	for _, ep := range tmdbResp.Episodes {
		still := ""
		if ep.StillPath != nil {
			still = *ep.StillPath
		}
		runtime := 0
		if ep.Runtime != nil {
			runtime = *ep.Runtime
		}
		name := ep.Name
		if name == "" {
			name = fmt.Sprintf("Épisode %d", ep.EpisodeNumber)
		}
		episodes = append(episodes, episodeInfo{
			ID:          ep.ID,
			Number:      ep.EpisodeNumber,
			Name:        name,
			Overview:    ep.Overview,
			StillPath:   still,
			AirDate:     ep.AirDate,
			Runtime:     runtime,
			VoteAverage: ep.VoteAverage,
			Watched:     watched[ep.EpisodeNumber],
		})
	}

	_ = json.NewEncoder(w).Encode(struct {
		TMDBID       int           `json:"tmdbId"`
		SeasonNumber int           `json:"seasonNumber"`
		Episodes     []episodeInfo `json:"episodes"`
	}{tmdbID, seasonNum, episodes})
}

func mapRelatedForRequest(items []models.RelatedMedia, fallbackType string) []requestRelatedItem {
	out := make([]requestRelatedItem, 0, len(items))
	for _, item := range items {
		mt := fallbackType
		if item.Type == models.TypeShow {
			mt = "tv"
		} else if item.Type == models.TypeMovie {
			mt = "movie"
		}
		out = append(out, requestRelatedItem{
			ID:           item.ID,
			MediaType:    mt,
			Title:        item.Title,
			Overview:     item.Overview,
			PosterPath:   extractPath(item.PosterURL),
			BackdropPath: extractPath(item.BackdropURL),
			ReleaseDate:  item.ReleaseDate,
			Rating:       item.VoteAverage,
			Status:       "unknown",
		})
	}
	return out
}

// extractPath extracts the relative TMDB path from a full image URL.
// e.g. "https://image.tmdb.org/t/p/w500/abc.jpg" -> "/abc.jpg"
func extractPath(fullURL string) string {
	if fullURL == "" {
		return ""
	}
	const marker = "/t/p/"
	idx := strings.Index(fullURL, marker)
	if idx < 0 {
		return ""
	}
	rest := fullURL[idx+len(marker):]
	slashIdx := strings.Index(rest, "/")
	if slashIdx < 0 {
		return ""
	}
	return rest[slashIdx:]
}

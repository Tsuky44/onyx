package handlers

import (
	"net/http"
	"sort"

	"project-player/server/models"
	"project-player/server/parental"
)

// Les listes vues d'un profil enfant (ADR 2026-12-18-fytroz-profil-enfant). Un
// parent peut lui en partager une ; elle n'y montre que les titres que
// l'enfant peut lancer. Un titre que le serveur n'a pas n'a pas d'âge connu :
// il est caché lui aussi.

// childListPosters est le nombre d'affiches de la vignette d'une liste, comme
// postersPerList du package watchlists.
const childListPosters = 4

// limitWatchList retire d'une liste ce que le profil enfant ne peut pas voir,
// et refait son résumé : un compte ou une affiche d'avant le tri dirait qu'il
// manque quelque chose.
func limitWatchList(titles parental.Titles, detail *models.WatchListDetail) {
	items := make([]models.WatchListItem, 0, len(detail.Items))
	for _, item := range detail.Items {
		if item.MediaID > 0 && titles.Has(item.MediaID) {
			items = append(items, item)
		}
	}
	detail.Items = items
	detail.ItemCount = len(items)
	detail.OnServerCount = len(items)
	detail.WatchedCount = 0
	detail.Posters = []string{}
	for _, item := range items {
		if item.Watched {
			detail.WatchedCount++
		}
		// Les éléments arrivent du plus récent ajout au plus ancien.
		if item.PosterURL != "" && len(detail.Posters) < childListPosters {
			detail.Posters = append(detail.Posters, item.PosterURL)
		}
	}
	detail.NextItem = nextVisibleItem(detail)
}

// nextVisibleItem est le premier titre non vu, dans l'ordre de la liste :
// catégorie après catégorie, puis les titres hors catégorie (le même ordre que
// watchlists.Store.progress).
func nextVisibleItem(detail *models.WatchListDetail) *models.WatchListNext {
	rank := map[int]int{}
	for i, section := range detail.Sections {
		rank[section.ID] = i + 1
	}
	order := func(item models.WatchListItem) int {
		if r := rank[item.SectionID]; r > 0 {
			return r
		}
		return len(detail.Sections) + 1
	}
	var todo []models.WatchListItem
	for _, item := range detail.Items {
		if !item.Watched {
			todo = append(todo, item)
		}
	}
	if len(todo) == 0 {
		return nil
	}
	sort.SliceStable(todo, func(i, j int) bool {
		a, b := todo[i], todo[j]
		if order(a) != order(b) {
			return order(a) < order(b)
		}
		if a.Position != b.Position {
			return a.Position < b.Position
		}
		return a.ID < b.ID
	})
	first := todo[0]
	return &models.WatchListNext{
		ID:           first.ID,
		MediaID:      first.MediaID,
		MediaType:    first.MediaType,
		Title:        first.Title,
		PosterURL:    first.PosterURL,
		ReleaseDate:  first.ReleaseDate,
		SeasonNumber: first.SeasonNumber,
	}
}

// limitWatchLists refait les résumés des listes d'un profil enfant, et retire
// celles des autres où il ne reste rien à voir : leur nom seul annoncerait ce
// qu'on lui cache. Une lecture par liste, ce qu'un profil enfant peut se
// permettre : il en voit peu.
func limitWatchLists(r *http.Request, userID int, child parental.Limit, resp *models.WatchListsResponse) error {
	if !child.Restricted() {
		return nil
	}
	titles, err := child.Titles()
	if err != nil {
		return err
	}
	limited := func(lists []models.WatchList, keepEmpty bool) ([]models.WatchList, error) {
		kept := []models.WatchList{}
		for _, list := range lists {
			detail, err := watchListStore().Get(userID, list.ID)
			if err != nil {
				return nil, err
			}
			if err := attachWatchListMedia(r, userID, detail.Items); err != nil {
				return nil, err
			}
			limitWatchList(titles, &detail)
			if len(detail.Items) == 0 && !keepEmpty {
				continue
			}
			detail.WatchList.ContainsItemID = list.ContainsItemID
			kept = append(kept, detail.WatchList)
		}
		return kept, nil
	}
	if resp.Mine, err = limited(resp.Mine, true); err != nil {
		return err
	}
	resp.Shared, err = limited(resp.Shared, false)
	return err
}

package handlers

import (
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"time"

	"project-player/server/models"
	"project-player/server/parental"

	"github.com/julienschmidt/httprouter"
)

// La page d'un enfant chez son parent (ADR
// 2026-12-18-fytroz-la-page-de-l-enfant) : ce qu'il voit, son temps d'écran,
// les titres choisis pour lui et ce qu'il a regardé. Être son parent suffit,
// et chaque route le vérifie.

const (
	// childPageHistory borne « Vu récemment ».
	childPageHistory = 30
	// « Ajouté pour toi » annonce des nouveautés : passé un mois, le titre est
	// avec les autres.
	addedForYouDays  = 30
	addedForYouItems = 20
)

type childPage struct {
	ID       int    `json:"id"`
	Username string `json:"username"`
	Avatar   string `json:"avatar"`
	// MaxAge et SelectionOnly disent ce qu'il voit.
	MaxAge        int                 `json:"max_age"`
	SelectionOnly bool                `json:"selection_only"`
	Guardians     []models.AccountRef `json:"guardians"`
	ScreenTime    parental.ScreenTime `json:"screen_time"`
	// Titles : ajoutés ou cachés par un parent, le dernier choix d'abord.
	Titles  []models.ChildTitle `json:"titles"`
	History []HistoryEntry      `json:"history"`
}

func loadChildPage(r *http.Request, childID int) (childPage, error) {
	child, err := LoadUser(childID)
	if err != nil {
		return childPage{}, fmt.Errorf("load child %d: %w", childID, err)
	}
	page := childPage{
		ID: child.ID, Username: child.Username, Avatar: child.Avatar, MaxAge: child.ChildMaxAge,
		SelectionOnly: child.ChildSelectionOnly, Guardians: child.Guardians,
	}
	if page.ScreenTime, err = parental.ScreenTimeOf(childID, time.Now()); err != nil {
		return childPage{}, err
	}
	marks, err := parental.MarksOf(childID)
	if err != nil {
		return childPage{}, err
	}
	if page.Titles, err = childTitles(marks); err != nil {
		return childPage{}, err
	}
	shown := make([]*models.Media, len(page.Titles))
	for i := range page.Titles {
		shown[i] = &page.Titles[i].Media
	}
	languageOf(r).media(shown...)
	if page.History, err = queryHistory(historyFilter{UserID: childID}, childPageHistory, 0); err != nil {
		return childPage{}, fmt.Errorf("history of child %d: %w", childID, err)
	}
	return page, nil
}

// childTitles joint à chaque choix la fiche de son titre, dans le même ordre.
func childTitles(marks []parental.Mark) ([]models.ChildTitle, error) {
	titles := make([]models.ChildTitle, 0, len(marks))
	if len(marks) == 0 {
		return titles, nil
	}
	ids := make([]any, len(marks))
	for i, mark := range marks {
		ids[i] = mark.MediaID
	}
	medias, err := queryMediaList("Child titles", `
		SELECT `+mediaColumns+` FROM medias m WHERE m.id IN (`+sqlPlaceholders(len(ids))+`)`, ids...)
	if err != nil {
		return nil, fmt.Errorf("load titles of a child: %w", err)
	}
	byID := make(map[int]models.Media, len(medias))
	for _, m := range medias {
		byID[m.ID] = m
	}
	for _, mark := range marks {
		if m, ok := byID[mark.MediaID]; ok {
			titles = append(titles, models.ChildTitle{Media: m, Hidden: mark.Hidden, By: mark.By, At: mark.At, Age: mark.Age})
		}
	}
	return titles, nil
}

// recentlyAddedFor est la rangée « Ajouté pour toi » de l'accueil d'un enfant,
// nil pour un autre compte.
func recentlyAddedFor(userID int, child parental.Limit) ([]models.ChildTitle, error) {
	if !child.Restricted() {
		return nil, nil
	}
	marks, err := parental.MarksOf(userID)
	if err != nil {
		return nil, err
	}
	since := time.Now().AddDate(0, 0, -addedForYouDays)
	var recent []parental.Mark
	for _, mark := range marks {
		if !mark.Hidden && mark.At.After(since) && len(recent) < addedForYouItems {
			recent = append(recent, mark)
		}
	}
	return childTitles(recent)
}

// childOf lit l'enfant de :id, si l'appelant en est un parent ; sinon la
// réponse est déjà écrite.
func childOf(w http.ResponseWriter, ps httprouter.Params, userID int) (int, bool) {
	childID, err := strconv.Atoi(ps.ByName("id"))
	if err != nil {
		writeJSONError(w, http.StatusBadRequest, "Identifiant utilisateur invalide")
		return 0, false
	}
	if err := parental.RequireGuardian(userID, childID); err != nil {
		writeChildPageError(w, err)
		return 0, false
	}
	return childID, true
}

func writeChildPageError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, parental.ErrNotGuardian):
		writeNotGuardian(w)
	case errors.Is(err, parental.ErrBadAge):
		writeJSONError(w, http.StatusBadRequest, "Âge invalide")
	case errors.Is(err, parental.ErrBadRules):
		writeJSONError(w, http.StatusBadRequest, "Réglages du temps d'écran invalides")
	default:
		log.Printf("child page: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
	}
}

func writeChildPage(w http.ResponseWriter, r *http.Request, childID int) {
	page, err := loadChildPage(r, childID)
	if err != nil {
		writeChildPageError(w, err)
		return
	}
	writeRemoteJSON(w, page)
}

// GetChildPage rend la page d'un enfant (GET /api/me/children/:id).
func GetChildPage(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	if childID, ok := childOf(w, ps, userID); ok {
		writeChildPage(w, r, childID)
	}
}

// changeChild lit le corps dans body, applique le réglage et rend la page à
// jour.
func changeChild(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int, body any, change func(childID int) error) {
	childID, ok := childOf(w, ps, userID)
	if !ok {
		return
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	if err := change(childID); err != nil {
		writeChildPageError(w, err)
		return
	}
	writeChildPage(w, r, childID)
}

// SetChildView règle l'âge du profil, et s'il s'en tient aux titres de ses
// parents (PUT /api/me/children/:id).
func SetChildView(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var body struct {
		MaxAge        int  `json:"max_age"`
		SelectionOnly bool `json:"selection_only"`
	}
	changeChild(w, r, ps, userID, &body, func(childID int) error {
		return parental.SetChildView(userID, childID, body.MaxAge, body.SelectionOnly)
	})
}

// SetChildScreenTime remplace les règles du temps d'écran
// (PUT /api/me/children/:id/screen-time).
func SetChildScreenTime(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var rules parental.ScreenRules
	changeChild(w, r, ps, userID, &rules, func(childID int) error {
		return parental.SetScreenRules(userID, childID, rules)
	})
}

// GiveChildTime laisse l'enfant regarder encore un moment, quoi que disent les
// règles ; zéro reprend ce qui était accordé
// (POST /api/me/children/:id/extra-time).
func GiveChildTime(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	var body struct {
		Minutes int `json:"minutes"`
	}
	changeChild(w, r, ps, userID, &body, func(childID int) error {
		return parental.GiveTime(userID, childID, time.Duration(body.Minutes)*time.Minute, time.Now())
	})
}

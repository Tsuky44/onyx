// Package parental dit ce qu'un profil enfant a le droit de voir.
//
// Un profil enfant est un compte qui porte un âge (users.child_max_age). Il ne
// voit que les titres dont l'âge conseillé est connu et ne dépasse pas le sien :
// un titre sans classification lui reste caché, parce qu'une affiche de trop
// coûte plus cher qu'une affiche qui manque, et qu'un administrateur peut
// classer le titre à la main.
//
// L'âge d'un titre est celui qu'un administrateur a choisi (medias.manual_age),
// sinon celui des classifications de TMDB (title_ages, rempli par
// indexer.RunAgeFiller). title_ages est rangé par identité TMDB et non par
// fiche : une fiche corrigée à la main prend aussitôt l'âge du bon titre, ou
// redevient inconnue, et deux versions d'un même film ont le même.
//
// Un parent l'emporte sur l'âge, dans les deux sens : un titre ajouté se voit,
// un titre caché ne se voit pas (guardian.go). Il peut aussi s'en tenir à ce
// qu'il a ajouté (users.child_selection_only) : l'âge ne compte alors plus.
//
// Toute la règle est ici. Un handler demande la limite du compte (LimitOf) et
// s'en sert de trois façons : And dans une requête SQL, Allows pour une fiche
// nommée par la requête, Titles pour filtrer une liste déjà chargée. Voir l'ADR
// 2026-12-18-fytroz-profil-enfant.
package parental

import (
	"database/sql"
	"errors"
	"fmt"
	"strconv"

	"project-player/server/database"
)

// MinLimit et MaxLimit bornent l'âge d'un profil enfant. À 18 ans, il n'y a
// plus rien à cacher : ce n'est plus un profil enfant.
const (
	MinLimit = 1
	MaxLimit = 17
)

// ErrNotFound : le compte ou la fiche n'existe pas.
var ErrNotFound = errors.New("parental: not found")

// Limit est ce qu'un compte peut voir. La valeur zéro ne limite rien.
type Limit struct {
	userID, maxAge int
	selectionOnly  bool
}

// LimitOf lit la limite d'un compte. Le compte 0 est l'appel de MediaHub sans
// compte (mediaHubCaller) : il n'est pas limité. Une erreur doit arrêter
// l'appelant, jamais passer pour « pas de limite ».
func LimitOf(userID int) (Limit, error) {
	if userID == 0 {
		return Limit{}, nil
	}
	limit := Limit{userID: userID}
	err := database.DB.QueryRow(`SELECT child_max_age, child_selection_only FROM users WHERE id = ?`, userID).
		Scan(&limit.maxAge, &limit.selectionOnly)
	if errors.Is(err, sql.ErrNoRows) {
		return Limit{}, ErrNotFound
	}
	if err != nil {
		return Limit{}, fmt.Errorf("load child limit of user %d: %w", userID, err)
	}
	return limit, nil
}

// Restricted dit si le compte est un profil enfant.
func (l Limit) Restricted() bool { return l.maxAge > 0 }

// And rend la condition à ajouter au WHERE d'une requête qui lit des films ou
// des séries sous alias : vide pour un compte sans limite, dont les requêtes ne
// changent pas. L'âge et le compte y sont écrits en clair plutôt que par un
// « ? » : ce sont des entiers lus en base, et l'ordre des paramètres de la
// requête reste le sien.
//
// Un âge inconnu vaut NULL, et NULL <= 12 n'est pas vrai : le titre est caché,
// sauf si un parent l'a ajouté.
func (l Limit) And(alias string) string {
	if !l.Restricted() {
		return ""
	}
	child := strconv.Itoa(l.userID)
	if l.selectionOnly {
		return ` AND ` + addedSQL(child, alias)
	}
	return fmt.Sprintf(` AND ((%s <= %d AND NOT %s) OR %s)`,
		ageSQL(alias), l.maxAge, hiddenSQL(child, alias), addedSQL(child, alias))
}

func ageSQL(alias string) string {
	return fmt.Sprintf(`COALESCE(%[1]s.manual_age, (
			SELECT title_age.min_age FROM title_ages title_age
			WHERE title_age.media_type = %[1]s.type AND title_age.tmdb_id = %[1]s.tmdb_id))`, alias)
}

// Allows dit si le compte peut voir cette fiche. Une saison ou un épisode suit
// sa série. Une fiche qui n'existe pas n'est pas visible.
func (l Limit) Allows(mediaID int) (bool, error) {
	if !l.Restricted() {
		return true, nil
	}
	var visible bool
	err := database.DB.QueryRow(titleOfMedia+`
		SELECT EXISTS (
			SELECT 1 FROM medias m JOIN line ON line.id = m.id
			WHERE m.type IN ('movie', 'show')`+l.And("m")+`)`, mediaID).Scan(&visible)
	if err != nil {
		return false, fmt.Errorf("check child limit on media %d: %w", mediaID, err)
	}
	return visible, nil
}

// titleOfMedia remonte d'une fiche à son film ou à sa série. Un épisode pend à
// sa saison, ou directement à sa série.
const titleOfMedia = `
		WITH RECURSIVE line(id, parent_id) AS (
			SELECT id, parent_id FROM medias WHERE id = ?
			UNION
			SELECT up.id, up.parent_id FROM medias up JOIN line ON up.id = line.parent_id
		)`

// Titles est l'ensemble des films et des séries que le compte peut voir.
type Titles struct {
	all bool
	ids map[int]bool
}

// Has dit si le film ou la série est visible.
func (t Titles) Has(titleID int) bool { return t.all || t.ids[titleID] }

// Titles lit les films et les séries visibles, en une requête. Sans limite,
// rien n'est lu.
func (l Limit) Titles() (Titles, error) {
	if !l.Restricted() {
		return Titles{all: true}, nil
	}
	rows, err := database.DB.Query(`
		SELECT m.id FROM medias m WHERE m.type IN ('movie', 'show')` + l.And("m"))
	if err != nil {
		return Titles{}, fmt.Errorf("list titles of a child profile: %w", err)
	}
	defer rows.Close()
	visible := Titles{ids: map[int]bool{}}
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return Titles{}, fmt.Errorf("scan title of a child profile: %w", err)
		}
		visible.ids[id] = true
	}
	if err := rows.Err(); err != nil {
		return Titles{}, fmt.Errorf("list titles of a child profile: %w", err)
	}
	return visible, nil
}

package handlers

import (
	"fmt"
	"testing"

	"project-player/server/database"
	"project-player/server/models"
)

// harryAnswers est ce que TMDB répond à « harry » : Harry Palmer avant Harry
// Potter, et des films plus ou moins connus.
var harryAnswers = map[string]string{
	"/search/collection?harry": `{"results":[
		{"id":7,"name":"Harry Palmer - Saga","poster_path":"/palmer.jpg"},
		{"id":8,"name":"Harry sans affiche"},
		{"id":1241,"name":"Harry Potter - Saga","poster_path":"/p.jpg"}]}`,
	"/search/movie?harry": `{"results":[
		{"id":90,"title":"L'Inspecteur Harry","vote_count":3000},
		{"id":91,"title":"Un film sans rapport","vote_count":90000},
		{"id":671,"title":"Harry Potter à l'école des sorciers","vote_count":28000},
		{"id":672,"title":"Harry Potter et la Chambre des secrets","vote_count":22000}]}`,
	"/movie/90":  `{"belongs_to_collection":null}`,
	"/movie/91":  `{"belongs_to_collection":{"id":99,"name":"Sans rapport - Saga","poster_path":"/x.jpg"}}`,
	"/movie/671": `{"belongs_to_collection":{"id":1241,"name":"Harry Potter - Saga","poster_path":"/p.jpg"}}`,
	"/movie/672": `{"belongs_to_collection":{"id":1241,"name":"Harry Potter - Saga","poster_path":"/p.jpg"}}`,
}

func describeSagas(found []models.CollectionMatch) string {
	out := ""
	for _, saga := range found {
		out += fmt.Sprintf("%d owned=%d related=%v; ", saga.ID, saga.Owned, saga.Related)
	}
	return out
}

func TestTheBestKnownSagaComesFirst(t *testing.T) {
	world := setupChildWorld(t)
	t.Setenv("TMDB_API_KEY", "cle-tmdb")
	setupCollections(t, harryAnswers)
	run := func(stmt string) {
		t.Helper()
		if _, err := database.DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}

	// Les films Harry Potter sont sur le serveur : Harry Palmer passe après.
	want := "1241 owned=2 related=false; 7 owned=0 related=false; "
	if got := describeSagas(searchCollections(t, "harry", world.parent)); got != want {
		t.Errorf("avec les films = %s\nattendu %s", got, want)
	}

	// Aucun film : la plus connue d'abord, et rien n'est du serveur.
	run(`DELETE FROM medias WHERE id IN (501, 502)`)
	want = "1241 owned=0 related=false; 7 owned=0 related=false; "
	if got := describeSagas(searchCollections(t, "harry", world.parent)); got != want {
		t.Errorf("sans les films = %s\nattendu %s", got, want)
	}

	// La série seule : la saga est de la maison, Harry Palmer non.
	run(`INSERT INTO medias (id, type, title, tmdb_id) VALUES (505, 'show', 'Harry Potter', 224372)`)
	want = "1241 owned=0 related=true; 7 owned=0 related=false; "
	if got := describeSagas(searchCollections(t, "harry", world.parent)); got != want {
		t.Errorf("avec la série = %s\nattendu %s", got, want)
	}

	noRequest := createTestUser(t, "lea", false, models.Permissions{})
	if found := searchCollections(t, "harry", noRequest); len(found) != 0 {
		t.Errorf("sans droit de demander = %s", describeSagas(found))
	}
}

func TestATitleBelongsToTheSagaThatBearsItsName(t *testing.T) {
	for _, c := range []struct {
		title, saga string
		want        bool
	}{
		{"harry potter", "Harry Potter - Saga", true},
		{"star wars andor", "Star Wars Collection", true},
		{"harry potters", "Harry Potter - Saga", false},
		{"ted lasso", "Ted - Saga", false},
		{"ted", "Ted - Saga", true},
		{"saga", "Saga", true},
	} {
		if got := inUniverse(c.title, sagaUniverse(c.saga)); got != c.want {
			t.Errorf("%q dans %q = %v, attendu %v", c.title, c.saga, got, c.want)
		}
	}
}

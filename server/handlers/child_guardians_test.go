package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"project-player/server/models"
	"project-player/server/parental"
	"project-player/server/playbackauth"

	"github.com/julienschmidt/httprouter"
)

func childParams(mediaID, childID int) httprouter.Params {
	return httprouter.Params{{Key: "id", Value: fmt.Sprint(mediaID)}, {Key: "child", Value: fmt.Sprint(childID)}}
}

func setGuardians(t *testing.T, caller, child int, body string) (int, models.User) {
	t.Helper()
	code, raw := call(SetChildGuardians, http.MethodPut, "/", body, idParams(child), caller)
	var user models.User
	if code == http.StatusOK {
		if err := json.Unmarshal([]byte(raw), &user); err != nil {
			t.Fatal(err)
		}
	}
	return code, user
}

// Le parcours entier : l'administrateur choisit le parent, qui n'a aucun droit ;
// le parent ajoute la série, l'enfant la voit partout et la lit ; reprise, elle
// disparaît et la lecture s'arrête.
func TestAParentAddsASeriesToTheirChild(t *testing.T) {
	world := setupChildWorld(t)
	saved := PlaybackTickets
	t.Cleanup(func() { PlaybackTickets = saved })
	PlaybackTickets = playbackauth.NewStore()
	mum := createTestUser(t, "maman", false, models.Permissions{})

	code, child := setGuardians(t, world.parent, world.child, fmt.Sprintf(`{"guardian_ids":[%d]}`, mum))
	if code != http.StatusOK || len(child.Guardians) != 1 || child.Guardians[0] != (models.AccountRef{ID: mum, Username: "maman"}) {
		t.Fatalf("SetChildGuardians : HTTP %d, %+v", code, child.Guardians)
	}
	if user, err := LoadUser(mum); err != nil || len(user.Children) != 1 || user.Children[0].ID != world.child || len(user.Guardians) != 0 {
		t.Fatalf("le parent connaît son enfant : %+v, %v", user, err)
	}

	shows := func() string {
		_, body := call(GetShows, http.MethodGet, "/api/shows", "", nil, world.child)
		return body
	}
	ticket := func(userID int, purpose string) (int, playbackTicketResponse) {
		code, body := call(CreatePlaybackTicket, http.MethodPost, "/api/playback/tickets",
			fmt.Sprintf(`{"media_id":%d,"purpose":%q}`, adultEpisode, purpose), nil, userID)
		var resp playbackTicketResponse
		_ = json.Unmarshal([]byte(body), &resp)
		return code, resp
	}
	if strings.Contains(shows(), "Dexter") {
		t.Fatal("la série est visible avant l'ajout")
	}

	code, body := call(AddTitleForChild, http.MethodPut, "/", "", childParams(adultShow, world.child), mum)
	var title parental.TitleChildren
	if err := json.Unmarshal([]byte(body), &title); err != nil || code != http.StatusOK {
		t.Fatalf("AddTitleForChild : HTTP %d %s", code, body)
	}
	if len(title.Children) != 1 || !title.Children[0].Added || !title.Children[0].Visible || title.Age == nil || *title.Age != 18 {
		t.Fatalf("réponse = %+v", title)
	}
	if !strings.Contains(shows(), "Dexter") {
		t.Error("la série ajoutée n'apparaît pas chez l'enfant")
	}
	code, playing := ticket(world.child, "")
	if code >= 300 {
		t.Fatalf("lecture de la série ajoutée : HTTP %d", code)
	}
	// Téléchargée par un adulte sur l'appareil du foyer, elle reste à l'enfant.
	if _, resp := ticket(world.parent, "download"); len(resp.AddedFor) != 1 || resp.AddedFor[0] != world.child || *resp.MinAge != 18 {
		t.Errorf("ticket de téléchargement = %+v", resp)
	}
	if len(playing.AddedFor) != 0 {
		t.Errorf("une lecture n'a pas à nommer les enfants : %+v", playing)
	}
	// Caché au lieu d'ajouté, le fichier du foyer ne reste pas à l'enfant.
	if code, _ := call(HideTitleForChild, http.MethodPut, "/", "", childParams(kidMovie, world.child), mum); code != http.StatusOK {
		t.Fatalf("HideTitleForChild : HTTP %d", code)
	}
	_, raw := call(CreatePlaybackTicket, http.MethodPost, "/", fmt.Sprintf(`{"media_id":%d,"purpose":"download"}`, kidMovie), nil, world.parent)
	var hidden playbackTicketResponse
	if err := json.Unmarshal([]byte(raw), &hidden); err != nil || len(hidden.HiddenFor) != 1 || hidden.HiddenFor[0] != world.child || len(hidden.AddedFor) != 0 {
		t.Errorf("ticket d'un titre caché = %s, %v", raw, err)
	}
	if code, _ := call(CreatePlaybackTicket, http.MethodPost, "/", fmt.Sprintf(`{"media_id":%d}`, kidMovie), nil, world.child); code != http.StatusNotFound {
		t.Errorf("l'enfant lit un titre caché : HTTP %d", code)
	}

	if code, _ := call(RemoveTitleForChild, http.MethodDelete, "/", "", childParams(adultShow, world.child), mum); code != http.StatusOK {
		t.Fatalf("RemoveTitleForChild : HTTP %d", code)
	}
	if strings.Contains(shows(), "Dexter") {
		t.Error("la série reprise reste visible")
	}
	if code, _ := call(UpdatePlaybackTicket, http.MethodPut, "/", fmt.Sprintf(`{"ticket":%q}`, playing.Ticket), nil, world.child); code != http.StatusNotFound {
		t.Errorf("renouvellement après le retrait : HTTP %d", code)
	}
}

func TestOnlyAnAdministratorChoosesTheParents(t *testing.T) {
	world := setupChildWorld(t)
	other := createTestUser(t, "voisin", false, models.Permissions{})
	for _, tt := range []struct {
		name, body string
		target     int
		want       int
	}{
		{"un autre enfant n'est pas un parent", fmt.Sprintf(`{"guardian_ids":[%d]}`, world.child), world.child, http.StatusBadRequest},
		{"un compte inconnu", `{"guardian_ids":[404]}`, world.child, http.StatusBadRequest},
		{"sans liste, rien ne s'efface", `{}`, world.child, http.StatusBadRequest},
		{"un compte ordinaire n'a pas de parent", `{"guardian_ids":[]}`, other, http.StatusConflict},
		{"une liste vide", `{"guardian_ids":[]}`, world.child, http.StatusOK},
	} {
		if code, _ := setGuardians(t, world.parent, tt.target, tt.body); code != tt.want {
			t.Errorf("%s : HTTP %d, attendu %d", tt.name, code, tt.want)
		}
	}

	// Sans être son parent, même le propriétaire n'ajoute rien ; l'enfant, lui,
	// est arrêté à la porte (RefuseChild).
	for _, caller := range []int{world.parent, other} {
		if code, body := call(AddTitleForChild, http.MethodPut, "/", "", childParams(adultShow, world.child), caller); code != http.StatusNotFound {
			t.Errorf("compte %d : HTTP %d %s", caller, code, body)
		}
	}
	if code, body := call(GetTitleChildren, http.MethodGet, "/", "", idParams(adultShow), other); code != http.StatusOK || strings.TrimSpace(body) != `{"age":18,"children":[]}` {
		t.Errorf("sans enfant : HTTP %d %s", code, body)
	}
	if code, _ := call(GetTitleChildren, http.MethodGet, "/", "", idParams(404), other); code != http.StatusNotFound {
		t.Errorf("fiche inconnue : HTTP %d", code)
	}
}

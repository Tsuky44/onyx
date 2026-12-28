package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// seedTonightAdmin ajoute à léa (1) un administrateur (2).
func seedTonightAdmin(t *testing.T) {
	t.Helper()
	seedTonight(t)
	if _, err := database.DB.Exec(`INSERT INTO users (id, username, password_hash, perm_manage_users) VALUES (2, 'admin', 'x', 1)`); err != nil {
		t.Fatal(err)
	}
}

func myTonight(t *testing.T) tonightResponse {
	t.Helper()
	recorder := httptest.NewRecorder()
	GetTonight(recorder, httptest.NewRequest(http.MethodGet, "/api/tonight", nil), nil, 1)
	return readTonight(t, recorder)
}

func setMyTonight(body string) *httptest.ResponseRecorder {
	recorder := httptest.NewRecorder()
	SetMyTonight(recorder, httptest.NewRequest(http.MethodPut, "/api/me/tonight", strings.NewReader(body)), nil, 1)
	return recorder
}

// setUserTonight : le compte by règle celui de léa.
func setUserTonight(t *testing.T, by int, body string) models.User {
	t.Helper()
	recorder := httptest.NewRecorder()
	SetUserTonight(recorder, httptest.NewRequest(http.MethodPut, "/api/users/1/tonight", strings.NewReader(body)),
		httprouter.Params{{Key: "id", Value: "1"}}, by)
	var user models.User
	if err := json.Unmarshal(recorder.Body.Bytes(), &user); err != nil || recorder.Code != http.StatusOK {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
	return user
}

func TestAnAccountTurnsItsOwnTonightIdeasOffAndOnAgain(t *testing.T) {
	seedTonightAdmin(t)
	if answer := readTonight(t, setMyTonight(`{"enabled":false}`)); answer.Off != tonightOffSelf || len(answer.Ideas) != 0 || answer.Idea != nil {
		t.Fatalf("coupées : %+v", answer)
	}
	if answer := myTonight(t); answer.Off != tonightOffSelf || len(answer.Ideas) != 0 {
		t.Fatalf("relues : %+v", answer)
	}
	// L'administration voit la même chose, et peut les remettre.
	if user, err := LoadUser(1); err != nil || user.TonightOff != tonightOffSelf {
		t.Fatalf("fiche : %q, %v", user.TonightOff, err)
	}
	if user := setUserTonight(t, 2, `{"enabled":true}`); user.TonightOff != "" {
		t.Fatalf("remises : %q", user.TonightOff)
	}
	if answer := myTonight(t); answer.Off != "" || len(answer.Ideas) != 2 {
		t.Fatalf("revenues : %+v", answer)
	}
}

func TestOnlyAnAdministratorUndoesWhatAnAdministratorTurnedOff(t *testing.T) {
	seedTonightAdmin(t)
	if user := setUserTonight(t, 2, `{"enabled":false}`); user.TonightOff != tonightOffAdmin {
		t.Fatalf("fiche : %q", user.TonightOff)
	}
	for _, body := range []string{`{"enabled":true}`, `{"enabled":false}`} {
		if recorder := setMyTonight(body); recorder.Code != http.StatusForbidden {
			t.Errorf("%s : HTTP %d", body, recorder.Code)
		}
	}
	if answer := myTonight(t); answer.Off != tonightOffAdmin || len(answer.Ideas) != 0 {
		t.Errorf("réponse : %+v", answer)
	}
}

// Un administrateur qui règle son propre compte depuis la liste garde la main
// dessus dans « Mon compte ».
func TestAnAdministratorTurningOffTheirOwnIdeasIsTheirOwnChoice(t *testing.T) {
	seedTonightAdmin(t)
	if _, err := database.DB.Exec(`UPDATE users SET perm_manage_users = 1 WHERE id = 1`); err != nil {
		t.Fatal(err)
	}
	if user := setUserTonight(t, 1, `{"enabled":false}`); user.TonightOff != tonightOffSelf {
		t.Fatalf("fiche : %q", user.TonightOff)
	}
}

func TestTheServerTurnsTonightIdeasOffForEveryoneAndKeepsEachChoice(t *testing.T) {
	seedTonightAdmin(t)
	off, on := false, true
	saved, err := config.ApplyUpdate(config.UpdateRequest{TonightEnabled: &off})
	if err != nil || saved.TonightEnabled {
		t.Fatalf("%+v, %v", saved.TonightEnabled, err)
	}
	if answer := myTonight(t); answer.Off != tonightOffServer || len(answer.Ideas) != 0 {
		t.Fatalf("réponse : %+v", answer)
	}
	if answer := readTonight(t, setMyTonight(`{"enabled":false}`)); answer.Off != tonightOffServer {
		t.Fatalf("réponse : %+v", answer)
	}
	if saved, err = config.ApplyUpdate(config.UpdateRequest{TonightEnabled: &on}); err != nil || !saved.TonightEnabled {
		t.Fatalf("%+v, %v", saved.TonightEnabled, err)
	}
	if answer := myTonight(t); answer.Off != tonightOffSelf {
		t.Errorf("le choix du compte est perdu : %+v", answer)
	}
}

func TestNoEveningNotificationOnceTonightIdeasAreOff(t *testing.T) {
	for name, cut := range map[string]func(t *testing.T){
		"par le compte":         func(t *testing.T) { setMyTonight(`{"enabled":false}`) },
		"par un administrateur": func(t *testing.T) { setUserTonight(t, 2, `{"enabled":false}`) },
		"pour le serveur": func(t *testing.T) {
			off := false
			if _, err := config.ApplyUpdate(config.UpdateRequest{TonightEnabled: &off}); err != nil {
				t.Fatal(err)
			}
		},
	} {
		t.Run(name, func(t *testing.T) {
			seedTonightAdmin(t)
			sent := captureNotices(t)
			subscribePhone(t, "tonight_idea")
			cut(t)
			announceAt(t, tonightAt(1))
			if len(sent.messages) != 0 {
				t.Errorf("%d notifications", len(sent.messages))
			}
		})
	}
}

func TestATonightChoiceNeedsAnAnswer(t *testing.T) {
	seedTonightAdmin(t)
	for _, body := range []string{`{}`, `non`} {
		if recorder := setMyTonight(body); recorder.Code != http.StatusBadRequest {
			t.Errorf("%s : HTTP %d", body, recorder.Code)
		}
	}
}

package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/models"
)

// setArrivalRights règle le profil par défaut le temps du test : le cache des
// réglages, lui, survit à la base.
func setArrivalRights(t *testing.T, p models.Permissions) {
	t.Helper()
	if err := config.SetArrivalPermissions(p); err != nil {
		t.Fatalf("set arrival permissions: %v", err)
	}
	t.Cleanup(func() {
		if err := config.SetArrivalPermissions(models.DefaultPermissions()); err != nil {
			t.Errorf("reset arrival permissions: %v", err)
		}
	})
}

func changeRights(t *testing.T, callerID int, body string) (int, string) {
	t.Helper()
	return call(UpdateAccountRights, http.MethodPut, "/api/account-rights", body, nil, callerID)
}

func rightsOf(t *testing.T, id int) models.Permissions {
	t.Helper()
	user, err := LoadUser(id)
	if err != nil {
		t.Fatalf("LoadUser(%d): %v", id, err)
	}
	return user.Permissions
}

func TestANewAccountArrivesWithTheDefaultProfile(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	inviterID := createTestUser(t, "frere", false, models.Permissions{InviteUsers: true})
	want := models.Permissions{RequestMedia: true, ShareMedia: true}
	setArrivalRights(t, want)

	// Par un lien, d'un administrateur ou d'un inviteur sans gabarit.
	for name, inviter := range map[string]int{"lea": ownerID, "max": inviterID} {
		if got := createInvitation(t, inviter).Grants; got != want {
			t.Errorf("lien de %d : %+v, attendu %+v", inviter, got, want)
		}
		if rec := registerWithToken(t, name, createInvitation(t, inviter).Token); rec.Code != http.StatusOK {
			t.Fatalf("register %s: %d %s", name, rec.Code, rec.Body)
		}
		var id int
		if err := database.DB.QueryRow(`SELECT id FROM users WHERE username = ?`, name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		if got := rightsOf(t, id); got != want {
			t.Errorf("%s arrive avec %+v, attendu %+v", name, got, want)
		}
	}

	// Par une demande acceptée sans rien choisir.
	openAccessRequest(t, "ami")
	rec := approveAccess(t, pendingRequestID(t, "ami"), ownerID, "")
	var created models.User
	if err := json.Unmarshal(rec.Body.Bytes(), &created); err != nil {
		t.Fatalf("approve: %d %s", rec.Code, rec.Body)
	}
	if created.Permissions != want {
		t.Errorf("la demande acceptée donne %+v, attendu %+v", created.Permissions, want)
	}
}

// Le gabarit choisi pour un inviteur l'emporte : le profil par défaut ne sert
// que quand personne n'a rien choisi.
func TestTheTemplateOfAnInviterWinsOverTheDefaultProfile(t *testing.T) {
	setupAuthDB(t)
	inviterID := createTestUser(t, "frere", false, models.Permissions{InviteUsers: true})
	setInviteGrants(t, inviterID, models.Permissions{RequestMedia: true})
	setArrivalRights(t, models.Permissions{DeleteMedia: true})

	if got := createInvitation(t, inviterID).Grants; got != (models.Permissions{RequestMedia: true}) {
		t.Errorf("lien : %+v", got)
	}
}

func TestTheDefaultProfileCanGrantNothing(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	setArrivalRights(t, models.Permissions{})

	config.LoadCache()
	if got := createInvitation(t, ownerID).Grants; got != (models.Permissions{}) {
		t.Errorf("un profil vide est devenu %+v", got)
	}
}

func TestSaveAccountDefaults(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	managerID := createTestUser(t, "gerant", false, models.Permissions{ManageUsers: true, RequestMedia: true})
	setArrivalRights(t, models.DefaultPermissions())

	cases := []struct {
		name   string
		caller int
		body   string
		status int
	}{
		{"sans droits", ownerID, `{}`, http.StatusBadRequest},
		{"la gestion des comptes", ownerID, `{"permissions":{"manage_users":true}}`, http.StatusBadRequest},
		{"un droit que l'appelant n'a pas", managerID, `{"permissions":{"request_media":true,"delete_media":true}}`, http.StatusForbidden},
		{"un droit qu'il a", managerID, `{"permissions":{}}`, http.StatusOK},
		{"le propriétaire", ownerID, `{"permissions":{"share_media":true}}`, http.StatusOK},
	}
	for _, c := range cases {
		before := config.ArrivalPermissions()
		status, body := call(SaveAccountDefaults, http.MethodPut, "/api/account-defaults", c.body, nil, c.caller)
		if status != c.status {
			t.Errorf("%s : %d %s, attendu %d", c.name, status, body, c.status)
		}
		if status != http.StatusOK && config.ArrivalPermissions() != before {
			t.Errorf("%s : refusé, mais enregistré", c.name)
		}
	}
	if _, body := call(GetAccountDefaults, http.MethodGet, "/api/account-defaults", "", nil, ownerID); !strings.Contains(body, `"share_media":true`) {
		t.Errorf("le profil relu : %s", body)
	}
}

// Ce qu'on ne touche pas reste ce qu'il est pour chacun.
func TestRightsOfSeveralAccountsKeepWhatIsNotNamed(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	lea := createTestUser(t, "lea", false, models.Permissions{RequestMedia: true, DeleteMedia: true})
	max := createTestUser(t, "max", false, models.Permissions{ManageLibrary: true})

	status, body := changeRights(t, ownerID,
		fmt.Sprintf(`{"user_ids":[%d,%d,%d],"grant":["share_media"],"revoke":["delete_media"]}`, lea, max, lea))
	if status != http.StatusOK {
		t.Fatalf("%d %s", status, body)
	}
	var users []models.User
	if err := json.Unmarshal([]byte(body), &users); err != nil || len(users) != 2 {
		t.Fatalf("réponse : %v %s", err, body)
	}
	if got := rightsOf(t, lea); got != (models.Permissions{RequestMedia: true, ShareMedia: true}) {
		t.Errorf("lea : %+v", got)
	}
	if got := rightsOf(t, max); got != (models.Permissions{ManageLibrary: true, ShareMedia: true}) {
		t.Errorf("max : %+v", got)
	}
}

// Un compte refusé, et aucun ne change.
func TestRightsOfSeveralAccountsChangeTogetherOrNotAtAll(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	managerID := createTestUser(t, "gerant", false, models.Permissions{ManageUsers: true, RequestMedia: true})
	lea := createTestUser(t, "lea", false, models.Permissions{})
	better := createTestUser(t, "mieux", false, models.Permissions{DeleteMedia: true})
	child := createTestUser(t, "enfant", false, models.Permissions{})
	if _, err := database.DB.Exec(`UPDATE users SET child_max_age = 10 WHERE id = ?`, child); err != nil {
		t.Fatal(err)
	}

	cases := []struct {
		name   string
		caller int
		other  int
		right  string
		status int
	}{
		{"le propriétaire", managerID, ownerID, "request_media", http.StatusForbidden},
		{"un compte mieux doté", managerID, better, "request_media", http.StatusForbidden},
		{"un profil enfant", ownerID, child, "request_media", http.StatusConflict},
		{"un compte inconnu", ownerID, 999, "request_media", http.StatusNotFound},
		{"un droit que l'appelant n'a pas", managerID, managerID, "delete_media", http.StatusForbidden},
		{"un droit inconnu", ownerID, managerID, "tout", http.StatusBadRequest},
	}
	for _, c := range cases {
		status, body := changeRights(t, c.caller,
			fmt.Sprintf(`{"user_ids":[%d,%d],"grant":[%q]}`, lea, c.other, c.right))
		if status != c.status {
			t.Errorf("%s : %d %s, attendu %d", c.name, status, body, c.status)
		}
		if got := rightsOf(t, lea); got != (models.Permissions{}) {
			t.Fatalf("%s : lea a changé quand même, %+v", c.name, got)
		}
	}
	for _, body := range []string{
		`{"user_ids":[],"grant":["request_media"]}`,
		fmt.Sprintf(`{"user_ids":[%d]}`, lea),
		fmt.Sprintf(`{"user_ids":[%d],"grant":["share_media"],"revoke":["share_media"]}`, lea),
	} {
		if status, _ := changeRights(t, ownerID, body); status != http.StatusBadRequest {
			t.Errorf("%s : %d, attendu 400", body, status)
		}
	}
}

// Retirés ensemble, les deux derniers administrateurs ne passent pas chacun
// pour l'avant-dernier.
func TestTheLastAdministratorsCannotBeRemovedTogether(t *testing.T) {
	setupAuthDB(t)
	paul := createTestUser(t, "paul", false, models.AllPermissions())
	nina := createTestUser(t, "nina", false, models.AllPermissions())

	status, _ := changeRights(t, paul,
		fmt.Sprintf(`{"user_ids":[%d,%d],"revoke":["manage_users"]}`, paul, nina))
	if status != http.StatusBadRequest {
		t.Fatalf("status %d, attendu 400", status)
	}
	if !rightsOf(t, paul).ManageUsers || !rightsOf(t, nina).ManageUsers {
		t.Error("le serveur n'a plus d'administrateur")
	}
}

func TestRemovingTheRightToInviteFromSeveralAccountsKillsTheirLinks(t *testing.T) {
	setupAuthDB(t)
	ownerID := createTestUser(t, "owner", true, models.AllPermissions())
	lea := createTestUser(t, "lea", false, models.Permissions{InviteUsers: true})
	max := createTestUser(t, "max", false, models.Permissions{InviteUsers: true})
	tokens := []string{createInvitation(t, lea).Token, createInvitation(t, max).Token}

	if status, body := changeRights(t, ownerID,
		fmt.Sprintf(`{"user_ids":[%d,%d],"revoke":["invite_users"]}`, lea, max)); status != http.StatusOK {
		t.Fatalf("%d %s", status, body)
	}
	for _, token := range tokens {
		if rec := registerWithToken(t, "ami", token); rec.Code != http.StatusForbidden {
			t.Errorf("le lien %s marche encore : %d", token, rec.Code)
		}
	}
}

// Un administrateur des comptes ne fait pas entrer quelqu'un de mieux doté que
// lui : il se connecterait à sa place.
func TestAnArrivalCannotOutrankWhoLetsItIn(t *testing.T) {
	setupAuthDB(t)
	createTestUser(t, "owner", true, models.AllPermissions())
	managerID := createTestUser(t, "gerant", false, models.Permissions{ManageUsers: true, RequestMedia: true})

	rec := httptest.NewRecorder()
	CreateInvitation(rec, httptest.NewRequest(http.MethodPost, "/api/invitations",
		strings.NewReader(`{"grants":{"manage_settings":true}}`)), nil, managerID)
	if rec.Code != http.StatusForbidden {
		t.Errorf("lien : %d, attendu 403", rec.Code)
	}

	openAccessRequest(t, "ami")
	if rec := approveAccess(t, pendingRequestID(t, "ami"), managerID,
		`{"permissions":{"manage_settings":true}}`); rec.Code != http.StatusForbidden {
		t.Errorf("demande : %d, attendu 403", rec.Code)
	}
}

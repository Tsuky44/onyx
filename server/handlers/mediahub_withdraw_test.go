package handlers

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// Chacun retire ses propres demandes : Onyx relit celles du compte et ne
// supprime que des lignes qui y figurent.

func withdraw(t *testing.T, body string) *httptest.ResponseRecorder {
	t.Helper()
	recorder := httptest.NewRecorder()
	MediaHubWithdrawRequests(recorder, httptest.NewRequest(http.MethodPost, "/api/requests/mine/withdraw", strings.NewReader(body)), nil, 1)
	return recorder
}

// ownRequests rend la demande 40 du contrat, la seule du compte.
func ownRequests(t *testing.T) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("scope") != "mine" {
			t.Errorf("portée lue = %q, attendu mine", r.URL.Query().Get("scope"))
		}
		_, _ = w.Write(mediaHubContract(t, "requests_list.json"))
	}
}

func TestWithdrawDeletesALineTheAccountRequested(t *testing.T) {
	seedRequestUser(t, 1, "lea")
	deleted := 0
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": ownRequests(t),
		"DELETE /requests/40": func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("X-Player-Username") != "lea" {
				t.Errorf("supprimée au nom de %q", r.Header.Get("X-Player-Username"))
			}
			deleted++
			w.WriteHeader(http.StatusNoContent)
		},
	})
	recorder := withdraw(t, `{"requestIds":[40]}`)
	if recorder.Code != http.StatusOK || deleted != 1 {
		t.Fatalf("HTTP %d, %d suppression(s) : %s", recorder.Code, deleted, recorder.Body.String())
	}
}

func TestWithdrawRefusesALineOfSomeoneElse(t *testing.T) {
	seedRequestUser(t, 1, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": ownRequests(t),
		"DELETE /requests/41": func(w http.ResponseWriter, _ *http.Request) {
			t.Error("une ligne d'un autre compte ne part pas chez MediaHub")
		},
	})
	// 40 est au compte, 41 non : rien n'est supprimé.
	recorder := withdraw(t, `{"requestIds":[40,41]}`)
	if recorder.Code != http.StatusForbidden || !strings.Contains(recorder.Body.String(), "pas la vôtre") {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestWithdrawRelaysTheCompanionsRefusal(t *testing.T) {
	seedRequestUser(t, 1, "lea")
	v1Stub(t, map[string]http.HandlerFunc{
		"GET /requests": ownRequests(t),
		"DELETE /requests/40": func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusForbidden)
			_, _ = w.Write([]byte(`{"error":"Forbidden","code":"forbidden"}`))
		},
	})
	recorder := withdraw(t, `{"requestIds":[40]}`)
	if recorder.Code != http.StatusForbidden || !strings.Contains(recorder.Body.String(), "forbidden") {
		t.Fatalf("HTTP %d : %s", recorder.Code, recorder.Body.String())
	}
}

func TestWithdrawRefusesAnEmptyOrInvalidBody(t *testing.T) {
	for _, body := range []string{`{"requestIds":[]}`, `{"requestIds":[0]}`, `pas du json`} {
		if recorder := withdraw(t, body); recorder.Code != http.StatusBadRequest {
			t.Errorf("%s : HTTP %d", body, recorder.Code)
		}
	}
}

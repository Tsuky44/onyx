package handlers

import (
	"encoding/json"
	"net/http"

	"project-player/server/mediahub"

	"github.com/julienschmidt/httprouter"
)

// Chacun retire ses propres demandes (POST /api/requests/mine/withdraw) : la
// suppression de la modération reste à qui a manage_settings, mais une
// demande faite par erreur, ou devenue inutile, n'a pas à attendre un
// administrateur.
//
// Onyx vérifie d'abord que chaque ligne est bien au compte : il relit les
// demandes du compte chez le compagnon et refuse toute ligne qui n'y figure
// pas. Le compagnon juge ensuite, d'après le rôle du compte de même nom, s'il
// laisse supprimer (Overseerr et Jellyseerr ne laissent retirer que ce qui
// attend encore une décision) ; son refus remonte tel quel.

type withdrawRequest struct {
	RequestIDs []int `json:"requestIds"`
}

// MediaHubWithdrawRequests supprime des lignes que le compte a demandées.
func MediaHubWithdrawRequests(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var req withdrawRequest
	r.Body = http.MaxBytesReader(w, r.Body, 16<<10)
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil ||
		len(req.RequestIDs) == 0 || len(req.RequestIDs) > maxModeratedIDs {
		writeMediaHubError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	for _, id := range req.RequestIDs {
		if id <= 0 {
			writeMediaHubError(w, http.StatusBadRequest, "Corps de requête invalide")
			return
		}
	}
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	client := mediaHubClient(mediaHubHTTPClient)
	lots, err := client.Requests(r.Context(), account, mediahub.ScopeMine)
	if err != nil {
		writeMediaHubFailure(w, "MediaHubWithdrawRequests", err)
		return
	}
	own := map[int]bool{}
	for _, lot := range lots {
		for _, id := range lot.RequestIDs {
			own[id] = true
		}
	}
	for _, id := range req.RequestIDs {
		if !own[id] {
			writeMediaHubError(w, http.StatusForbidden, "Cette demande n’est pas la vôtre")
			return
		}
	}
	if err := client.Moderate(r.Context(), account, req.RequestIDs, mediahub.ActionDelete, ""); err != nil {
		writeMediaHubFailure(w, "MediaHubWithdrawRequests", err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(statusResponse{Status: "ok"})
}

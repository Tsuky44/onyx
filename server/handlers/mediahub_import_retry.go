package handlers

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/julienschmidt/httprouter"
)

// MediaHubRetryImport relance l'import d'une release dont l'import a échoué
// (POST /api/requests/transfers/:id/import). :id est celui de la release
// dans le suivi du titre. MediaHub le remet en file chez sorraa ; l'app relit
// ensuite le suivi, qui montre l'import tourner.
//
// Réservé à manage_settings (main.go), comme la modération et le choix d'une
// release : c'est un geste sur le gestionnaire de téléchargement. MediaHub
// vérifie en plus que le compte gère les téléchargements chez lui.
func MediaHubRetryImport(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	transferID, err := strconv.Atoi(ps.ByName("id"))
	if err != nil || transferID <= 0 {
		writeMediaHubError(w, http.StatusBadRequest, "Téléchargement invalide")
		return
	}
	account, ok := mediaHubAccountOrFail(w, userID)
	if !ok {
		return
	}
	if err := mediaHubClient(mediaHubHTTPClient).RetryImport(r.Context(), account, transferID); err != nil {
		writeMediaHubFailure(w, "MediaHubRetryImport", err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(statusResponse{Status: "ok"})
}

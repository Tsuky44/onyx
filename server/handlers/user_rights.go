package handlers

import (
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"net/http"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/i18n"
	"project-player/server/models"
	"project-player/server/notify"

	"github.com/julienschmidt/httprouter"
)

// Les droits des comptes : ceux d'un seul, de plusieurs d'un coup, et ceux que
// reçoit un compte qui arrive. Les règles sont ici et non dans l'app, qui n'est
// pas une garde : personne d'autre ne touche au propriétaire, un administrateur
// ne donne ni ne retire que ce qu'il a, et il en reste toujours un.

// maxRightsTargets borne les comptes changés d'un coup.
const maxRightsTargets = 500

// rightsChange est un compte et les droits qu'il va avoir.
type rightsChange struct {
	target       models.User
	permissions  models.Permissions
	inviteGrants models.Permissions
}

// rightsRefusal est le refus d'un changement : rien n'a été enregistré.
type rightsRefusal struct {
	status  int
	message string
}

// refuseRightsChange dit pourquoi caller ne peut pas faire ce changement ; nil
// s'il le peut.
func refuseRightsChange(caller models.User, change rightsChange) *rightsRefusal {
	target := change.target
	if target.IsOwner && !caller.IsOwner {
		return &rightsRefusal{http.StatusForbidden, i18n.Key("Les droits du propriétaire ne peuvent pas être modifiés")}
	}
	if !mayManage(caller, target) {
		return &rightsRefusal{http.StatusForbidden, errOutranked}
	}
	// Les droits d'un profil enfant se lisent à zéro : les réécrire perdrait
	// ceux que le compte retrouvera.
	if target.IsChild() {
		return &rightsRefusal{http.StatusConflict, i18n.Key("Un profil enfant n'a aucun droit : retirez d'abord le mode enfant")}
	}
	if changesBeyond(caller, target.Permissions, change.permissions) ||
		changesBeyond(caller, target.InviteGrants, change.inviteGrants) {
		return &rightsRefusal{http.StatusForbidden, errBeyondOwnRights}
	}
	return nil
}

// saveRights enregistre les changements ensemble, ou aucun.
func saveRights(caller models.User, changes []rightsChange) *rightsRefusal {
	for _, change := range changes {
		if refusal := refuseRightsChange(caller, change); refusal != nil {
			return refusal
		}
	}
	refusal, err := writeRights(changes)
	if err != nil {
		log.Printf("saveRights: %v", err)
		return &rightsRefusal{http.StatusInternalServerError, i18n.Key("Erreur interne du serveur")}
	}
	if refusal != nil {
		return refusal
	}

	for _, change := range changes {
		target := change.target
		// Sans le droit de partager, plus aucun lien public de ce compte ne fait
		// lire le serveur.
		if target.Permissions.ShareMedia && !change.permissions.ShareMedia {
			if err := revokeMediaShares(target.ID); err != nil {
				log.Printf("saveRights: revoke share links of %d: %v", target.ID, err)
			}
		}
		if target.ID != caller.ID && change.permissions != target.Permissions {
			notice := notify.Rights()
			notice.UserID = target.ID
			notices.Post(notice)
		}
	}
	return nil
}

func writeRights(changes []rightsChange) (*rightsRefusal, error) {
	tx, err := database.DB.Begin()
	if err != nil {
		return nil, err
	}
	defer tx.Rollback() //nolint:errcheck // sans effet une fois validée

	demoted := false
	for _, change := range changes {
		target, next, grants := change.target, change.permissions, change.inviteGrants
		if !next.InviteUsers {
			// Rien à garder pour qui n'invite pas.
			grants = models.Permissions{}
		}
		if _, err := tx.Exec(
			`UPDATE users SET
				perm_manage_settings = ?, perm_manage_library = ?, perm_manage_users = ?,
				perm_delete_media = ?, perm_invite_users = ?, perm_request_media = ?,
				perm_share_media = ?, invite_grants = ?
			 WHERE id = ?`,
			next.ManageSettings, next.ManageLibrary, next.ManageUsers,
			next.DeleteMedia, next.InviteUsers, next.RequestMedia,
			next.ShareMedia, models.EncodePermissions(grants), target.ID,
		); err != nil {
			return nil, err
		}
		// Retirer le droit d'inviter tue les liens déjà en circulation. Changer
		// le gabarit, non : une invitation légitime attend peut-être.
		if target.Permissions.InviteUsers && !next.InviteUsers {
			if err := revokePendingInvitations(tx, target.ID); err != nil {
				return nil, err
			}
		}
		demoted = demoted || (target.Permissions.ManageUsers && !next.ManageUsers)
	}

	// Compté après les écritures, dans la même transaction : retirés ensemble,
	// les deux derniers administrateurs passeraient chacun pour l'avant-dernier.
	if demoted {
		var admins int
		if err := tx.QueryRow(`SELECT COUNT(*) FROM users WHERE perm_manage_users = 1`).Scan(&admins); err != nil {
			return nil, err
		}
		if admins == 0 {
			return &rightsRefusal{http.StatusBadRequest, i18n.Key("Il doit rester au moins un administrateur")}, nil
		}
	}
	return nil, tx.Commit()
}

// UpdateUserPermissionsRequest is the body of PUT /api/users/:id/permissions.
// InviteGrants is the template the target's own invitation links will apply.
type UpdateUserPermissionsRequest struct {
	Permissions  models.Permissions  `json:"permissions"`
	InviteGrants *models.Permissions `json:"invite_grants"`
}

// UpdateUserPermissions réécrit les droits d'un compte
// (PUT /api/users/:id/permissions).
func UpdateUserPermissions(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	target, ok := loadTarget(w, ps)
	if !ok {
		return
	}
	caller, ok := loadCaller(w, userID)
	if !ok {
		return
	}
	// Avant de lire le corps : un compte intouchable se refuse quoi qu'on
	// demande.
	if refusal := refuseRightsChange(caller, rightsChange{target, target.Permissions, target.InviteGrants}); refusal != nil {
		writeJSONError(w, refusal.status, refusal.message)
		return
	}

	var req UpdateUserPermissionsRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	change := rightsChange{target, req.Permissions, target.InviteGrants}
	if req.InviteGrants != nil {
		change.inviteGrants = *req.InviteGrants
	}
	if refusal := saveRights(caller, []rightsChange{change}); refusal != nil {
		writeJSONError(w, refusal.status, refusal.message)
		return
	}
	writeUser(w, target.ID)
}

// accountRightsRequest donne et retire des droits à plusieurs comptes. Un droit
// qui n'est ni dans Grant ni dans Revoke reste ce qu'il est pour chacun : des
// comptes aux droits différents se changent sans être alignés.
type accountRightsRequest struct {
	UserIDs []int               `json:"user_ids"`
	Grant   []models.Permission `json:"grant"`
	Revoke  []models.Permission `json:"revoke"`
}

// valid refuse une demande vide, trop longue, ou qui donne et retire le même
// droit.
func (req accountRightsRequest) valid() bool {
	if len(req.UserIDs) == 0 || len(req.UserIDs) > maxRightsTargets ||
		len(req.Grant)+len(req.Revoke) == 0 {
		return false
	}
	known := models.AllPermissions()
	seen := map[models.Permission]bool{}
	for _, perm := range append(append([]models.Permission{}, req.Grant...), req.Revoke...) {
		if !known.Has(perm) || seen[perm] {
			return false
		}
		seen[perm] = true
	}
	return true
}

func (req accountRightsRequest) applyTo(p models.Permissions) models.Permissions {
	for _, perm := range req.Grant {
		p = p.With(perm, true)
	}
	for _, perm := range req.Revoke {
		p = p.With(perm, false)
	}
	return p
}

// UpdateAccountRights change les droits de plusieurs comptes
// (PUT /api/account-rights) et rend leurs fiches. Un seul compte refusé, et
// aucun ne change : une moitié faite obligerait à chercher laquelle.
func UpdateAccountRights(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var req accountRightsRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&req); err != nil || !req.valid() {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	caller, ok := loadCaller(w, userID)
	if !ok {
		return
	}

	changes := make([]rightsChange, 0, len(req.UserIDs))
	seen := map[int]bool{}
	for _, id := range req.UserIDs {
		if seen[id] {
			continue
		}
		seen[id] = true
		target, err := LoadUser(id)
		if errors.Is(err, sql.ErrNoRows) {
			writeJSONError(w, http.StatusNotFound, "Utilisateur introuvable")
			return
		}
		if err != nil {
			log.Printf("UpdateAccountRights: load %d: %v", id, err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
			return
		}
		changes = append(changes, rightsChange{target, req.applyTo(target.Permissions), target.InviteGrants})
	}
	if refusal := saveRights(caller, changes); refusal != nil {
		writeJSONError(w, refusal.status, refusal.message)
		return
	}

	users := make([]models.User, 0, len(changes))
	for _, change := range changes {
		user, err := LoadUser(change.target.ID)
		if err != nil {
			log.Printf("UpdateAccountRights: reload %d: %v", change.target.ID, err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
			return
		}
		users = append(users, user)
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(users)
}

// loadCaller charge le compte qui appelle ; sinon la réponse est déjà écrite.
func loadCaller(w http.ResponseWriter, userID int) (models.User, bool) {
	caller, err := LoadUser(userID)
	if err != nil {
		log.Printf("loadCaller %d: %v", userID, err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return models.User{}, false
	}
	return caller, true
}

// arrivalRights rend ce qu'un compte reçoit quand inviter le fait entrer, par un
// lien ou en acceptant une demande : le gabarit qu'un administrateur a fixé à
// cet inviteur, sinon le profil par défaut.
func arrivalRights(inviter models.User) models.Permissions {
	if inviter.InviteGrants != (models.Permissions{}) {
		return inviter.InviteGrants
	}
	return config.ArrivalPermissions()
}

// accountDefaults est le profil par défaut : les droits d'un compte qui arrive.
type accountDefaults struct {
	Permissions models.Permissions `json:"permissions"`
}

// GetAccountDefaults rend le profil par défaut (GET /api/account-defaults).
func GetAccountDefaults(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, _ int) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(accountDefaults{config.ArrivalPermissions()})
}

// SaveAccountDefaults change le profil par défaut (PUT /api/account-defaults).
// Les comptes et les liens déjà créés gardent leurs droits.
func SaveAccountDefaults(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var req struct {
		Permissions *models.Permissions `json:"permissions"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.Permissions == nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	// Ce profil sert aussi aux liens de ceux qui n'administrent rien : y mettre
	// manage_users ferait du droit d'inviter le droit de tout faire (ADR-0001).
	if req.Permissions.ManageUsers {
		writeJSONError(w, http.StatusBadRequest, "Le profil par défaut ne peut pas donner la gestion des utilisateurs")
		return
	}
	caller, ok := loadCaller(w, userID)
	if !ok {
		return
	}
	if changesBeyond(caller, config.ArrivalPermissions(), *req.Permissions) {
		writeJSONError(w, http.StatusForbidden, errBeyondOwnRights)
		return
	}
	if err := config.SetArrivalPermissions(*req.Permissions); err != nil {
		log.Printf("SaveAccountDefaults: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(accountDefaults{*req.Permissions})
}

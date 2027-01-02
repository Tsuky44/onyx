package config

import "project-player/server/models"

// KeyArrivalPermissions garde les droits du profil par défaut, dans l'encodage
// des gabarits d'invitation (ADR
// 2027-01-02-fytroz-un-profil-par-defaut-et-plusieurs-comptes-d-un-coup).
const KeyArrivalPermissions = "arrival_permissions"

// noArrivalPermissions dit « aucun droit » : setStored efface une valeur vide,
// et le réglage redeviendrait celui d'un serveur qui n'a rien choisi.
const noArrivalPermissions = "none"

// ArrivalPermissions rend les droits d'un compte qui arrive, quand personne ne
// les a choisis pour lui.
func ArrivalPermissions() models.Permissions {
	if v, ok := getStored(KeyArrivalPermissions); ok {
		return models.DecodePermissions(v)
	}
	return models.DefaultPermissions()
}

// SetArrivalPermissions les change, pour les prochains comptes seulement.
func SetArrivalPermissions(p models.Permissions) error {
	value := models.EncodePermissions(p)
	if value == "" {
		value = noArrivalPermissions
	}
	return setStored(KeyArrivalPermissions, value)
}

package handlers

import (
	"database/sql"

	"project-player/server/models"
)

// Les appareils d'un enfant, que ses parents voient et commandent comme les
// leurs (ADR 2026-12-18-fytroz-un-parent-pilote-les-appareils-de-son-enfant).
//
// L'appareil garde sa session, donc son compte : un titre lancé par le parent
// se lit chez l'enfant, avec sa progression, et n'y passe que s'il peut le voir.

// childRemoteDevices rend les appareils des enfants dont ce compte est un
// parent, un enfant après l'autre.
func childRemoteDevices(userID int, currentToken string) ([]remoteDevice, error) {
	parent, err := LoadUser(userID)
	if err != nil {
		return nil, err
	}
	here, hereKnown := sessionClientSnapshot(sessionKey(currentToken))
	var out []remoteDevice
	for _, child := range parent.Children {
		devices, err := ownRemoteDevices(child.ID, "")
		if err != nil {
			return nil, err
		}
		for _, d := range devices {
			// Le téléphone du parent garde souvent le compte de l'enfant dans
			// son carnet et attend aussi sa boîte : ce serait se piloter
			// soi-même.
			if hereKnown && d.view.OtherProfile && d.view.Name == here.device &&
				platformOf(d.view.Client) == platformOf(here.client) {
				continue
			}
			d.view.Child = &child
			out = append(out, d)
		}
	}
	return out, nil
}

// childOwning rend l'enfant owner si userID en est un parent, sql.ErrNoRows
// sinon : un compte étranger ne se distingue pas d'un appareil inconnu.
func childOwning(userID, owner int) (*models.AccountRef, error) {
	parent, err := LoadUser(userID)
	if err != nil {
		return nil, err
	}
	for _, child := range parent.Children {
		if child.ID == owner {
			return &child, nil
		}
	}
	return nil, sql.ErrNoRows
}

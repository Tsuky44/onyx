package config

import (
	"os"
	"strings"
	"sync"

	"project-player/server/webpush"
)

// keyPushVAPID : la clé privée qui signe les notifications (ADR 2026-12-24).
// Elle ne figure ni dans PublicSettings ni dans UpdateRequest.
const keyPushVAPID = "push_vapid_key"

var pushKeyMu sync.Mutex

// PushEnabled dit si le serveur envoie des notifications instantanées.
// PUSH_NOTIFICATIONS=off les coupe, pour un serveur qui ne doit appeler ni
// Google ni le relais du projet : les apps gardent alors leur relevé périodique.
func PushEnabled() bool {
	switch strings.ToLower(strings.TrimSpace(os.Getenv("PUSH_NOTIFICATIONS"))) {
	case "off", "false", "0", "no":
		return false
	}
	return true
}

// PushKey rend la clé du serveur auprès des services de push, tirée au premier
// appel puis gardée en base. La perdre oblige chaque appareil à se réabonner.
//
// Une clé illisible est une erreur, pas une raison d'en tirer une autre : la
// remplacer couperait tous les abonnés sans que personne ne l'ait décidé.
func PushKey() (*webpush.Key, error) {
	pushKeyMu.Lock()
	defer pushKeyMu.Unlock()
	if stored, ok := getStored(keyPushVAPID); ok {
		return webpush.ParseKey(stored)
	}
	key, err := webpush.NewKey()
	if err != nil {
		return nil, err
	}
	encoded, err := key.Encode()
	if err != nil {
		return nil, err
	}
	if err := setStored(keyPushVAPID, encoded); err != nil {
		return nil, err
	}
	return key, nil
}

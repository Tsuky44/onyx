package handlers

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"log"
	"net/http"

	"project-player/server/config"
	"project-player/server/database"
	"project-player/server/httpx"
	"project-player/server/i18n"
	"project-player/server/notify"
	"project-player/server/push"
	"project-player/server/safego"
	"project-player/server/webpush"

	"github.com/julienschmidt/httprouter"
)

// Les notifications instantanées (ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone).
//
// L'app s'abonne auprès du service de push de son téléphone avec la clé
// publique de ce serveur, puis lui confie l'adresse obtenue. Ce qui est
// annoncé, et à qui, est dans push_requests.go et tonight.go.

var pushSender = push.NewSender(
	func() *sql.DB { return database.DB }, config.PushKey, httpx.Standard)

// RunPush envoie les notifications et guette les nouvelles demandes. Rend la
// main aussitôt quand l'administrateur les a coupées.
func RunPush(ctx context.Context) {
	if !config.PushEnabled() {
		return
	}
	go safego.Forever("handlers.RunPush.sender", func() { pushSender.Run(ctx) })
	newRequestPush.run(ctx)
}

// pushKeyResponse est ce qu'un appareil lit avant de s'abonner.
type pushKeyResponse struct {
	PublicKey string `json:"public_key"`
	// Kinds : ce que ce serveur peut annoncer tel qu'il est réglé. L'app n'offre
	// pas d'interrupteur pour le reste.
	Kinds []push.Kind `json:"kinds"`
	// FollowsAccount : ce serveur tient les réglages de notifications du
	// compte ; l'app s'abonne à tout et le laisse trier.
	FollowsAccount bool `json:"follows_account"`
}

// pushKinds dit ce que ce serveur peut annoncer. L'idée du soir ne dépend que
// de lui ; les demandes, du compagnon réglé : Overseerr et Jellyseerr ne disent
// rien à Onyx du sort de l'une d'elles.
func pushKinds() []push.Kind {
	kinds := []push.Kind{push.KindTonightIdea}
	if !mediaHubClient(mediaHubHTTPClient).Configured() {
		return kinds
	}
	kinds = append(kinds, push.KindNewRequest)
	if mediaHubInboundKey() != "" {
		kinds = append(kinds, push.KindRequestUpdate)
	}
	return kinds
}

// pushSubscriptionRequest est l'abonnement d'un appareil. Kinds inconnues :
// ignorées. Language inconnue : celle de la requête.
type pushSubscriptionRequest struct {
	Endpoint string   `json:"endpoint"`
	P256DH   string   `json:"p256dh"`
	Auth     string   `json:"auth"`
	Language string   `json:"language"`
	Kinds    []string `json:"kinds"`
	// FollowsAccount : l'app suit les réglages du compte ; Kinds ne sert plus.
	FollowsAccount bool `json:"follows_account"`
	// UTCOffset, en minutes : l'heure de la personne, pour son silence de nuit.
	UTCOffset *int `json:"utc_offset"`
}

// maxPushSubscription : une adresse, deux clés et quelques mots.
const maxPushSubscription = 8 << 10

// GetPushKey rend la clé publique du serveur (GET /api/me/push).
func GetPushKey(w http.ResponseWriter, _ *http.Request, _ httprouter.Params, _ int) {
	if refusePushWhenOff(w) {
		return
	}
	key, err := config.PushKey()
	if err != nil {
		log.Printf("GetPushKey: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(pushKeyResponse{PublicKey: key.Public(), Kinds: pushKinds(), FollowsAccount: true})
}

// SavePushSubscription enregistre l'appareil de la session
// (PUT /api/me/push). L'app la rejoue à chaque lancement.
func SavePushSubscription(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	if refusePushWhenOff(w) {
		return
	}
	var body pushSubscriptionRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxPushSubscription)).Decode(&body); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Corps de requête invalide")
		return
	}
	subscription := push.Subscription{
		Session:  database.SessionTokenDigest(bearerToken(r)),
		UserID:   userID,
		Language: body.Language,
		Kinds:    push.KnownKinds(body.Kinds),
		Device:   webpush.Subscription{Endpoint: body.Endpoint, P256DH: body.P256DH, Auth: body.Auth},

		FollowsAccount: body.FollowsAccount,
	}
	if !i18n.Supported(subscription.Language) {
		subscription.Language = i18n.FromRequest(r)
	}
	if err := subscription.Device.Check(); err != nil {
		writeJSONError(w, http.StatusBadRequest, "Abonnement aux notifications invalide")
		return
	}
	if body.FollowsAccount {
		if err := adoptPhoneChoices(subscription, body.UTCOffset); err != nil {
			log.Printf("SavePushSubscription: %v", err)
			writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
			return
		}
	}
	switch err := push.Save(database.DB, subscription); {
	case errors.Is(err, push.ErrForeignHost):
		writeJSONError(w, http.StatusBadRequest, "Ce service de notifications n'est pas accepté par le serveur")
	case err != nil:
		log.Printf("SavePushSubscription: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
	default:
		// Le curseur d'un nouvel abonné se pose maintenant : attendre la minute
		// ferait passer pour ancienne une demande faite entre-temps.
		newRequestPush.nudge()
		w.WriteHeader(http.StatusNoContent)
	}
}

// DeletePushSubscription oublie l'appareil de la session
// (DELETE /api/me/push). Permise même notifications coupées.
func DeletePushSubscription(w http.ResponseWriter, r *http.Request, _ httprouter.Params, _ int) {
	if err := push.Delete(database.DB, database.SessionTokenDigest(bearerToken(r))); err != nil {
		log.Printf("DeletePushSubscription: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// adoptPhoneChoices reprend dans les réglages du compte ce que la personne
// avait choisi sur ce téléphone, la première fois que son app les suit : une
// notification qu'elle avait coupée ne doit pas revenir avec la mise à jour.
func adoptPhoneChoices(s push.Subscription, utcOffset *int) error {
	settings, err := notices.SettingsOf(s.UserID)
	if err != nil {
		return err
	}
	personal, changed := settings.Personal, false
	if utcOffset != nil && (personal.UTCOffset == nil || *personal.UTCOffset != *utcOffset) {
		personal.UTCOffset, changed = utcOffset, true
	}
	before, known, err := push.Of(database.DB, s.Session)
	if err != nil {
		return err
	}
	if known && !before.FollowsAccount {
		for legacy, kinds := range map[push.Kind][]notify.Kind{
			push.KindRequestUpdate: {notify.RequestApproved, notify.RequestDeclined, notify.RequestReady},
			push.KindTonightIdea:   {notify.TonightIdea},
			push.KindNewRequest:    {notify.NewRequest},
		} {
			for _, kind := range kinds {
				entry, _ := notify.Find(kind)
				channels := settings.Channels(entry)
				if _, chosen := personal.Overrides[kind]; !chosen && channels.Phone != before.Wants(legacy) {
					channels.Phone = before.Wants(legacy)
					personal.Overrides[kind], changed = channels, true
				}
			}
		}
	}
	if !changed {
		return nil
	}
	return notices.SavePersonal(s.UserID, personal)
}

func refusePushWhenOff(w http.ResponseWriter) bool {
	if config.PushEnabled() {
		return false
	}
	writeJSONError(w, http.StatusNotImplemented, "Les notifications instantanées sont coupées sur ce serveur")
	return true
}

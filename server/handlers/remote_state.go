package handlers

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"unicode/utf8"

	"project-player/server/remotecast"

	"github.com/julienschmidt/httprouter"
)

// L'état qu'un appareil publie pour sa télécommande, et l'attente de la
// télécommande. Voir server/remotecast/state.go et
// docs/adr/2026-12-03-tsuky-le-telephone-pilote-la-tele.md.

// Ce que vaut playback.
const (
	remotePlaybackIdle      = "idle"
	remotePlaybackStarting  = "starting"
	remotePlaybackPlaying   = "playing"
	remotePlaybackPaused    = "paused"
	remotePlaybackBuffering = "buffering"
)

const (
	// Un état tient en quelques centaines d'octets ; une série aux pistes
	// nombreuses en fait quelques kilo-octets.
	maxRemoteStateBytes = 32 << 10
	maxRemoteTracks     = 64
	maxRemoteTextRunes  = 300
	maxRemoteURLBytes   = 2048
	maxRemoteMs         = 7 * 24 * 3600 * 1000
	maxRemoteRate       = 4
	maxPromptSeconds    = 600
)

type remoteStateMedia struct {
	ID          int    `json:"id"`
	Title       string `json:"title"`
	ShowTitle   string `json:"show_title"`
	Season      int    `json:"season"`
	Episode     int    `json:"episode"`
	PosterURL   string `json:"poster_url"`
	BackdropURL string `json:"backdrop_url"`
}

type remoteStateEpisode struct {
	ID    int    `json:"id"`
	Title string `json:"title"`
}

type remoteStateTrack struct {
	ID    string `json:"id"`
	Label string `json:"label"`
	// Detail : la ligne sous le libellé (« S'adapte à la connexion »).
	Detail   string `json:"detail,omitempty"`
	Selected bool   `json:"selected"`
}

// remoteStateSetting : un réglage du lecteur (remotecast.Setting*) et ses
// choix, comme le menu à roue crantée les propose. Le téléphone en change un
// par l'ordre set_setting.
type remoteStateSetting struct {
	Key     string             `json:"setting"`
	Choices []remoteStateTrack `json:"choices"`
}

// RemoteState est ce que le lecteur d'un appareil annonce à sa télécommande.
type RemoteState struct {
	// Playback : idle, starting, playing, paused ou buffering.
	Playback string            `json:"playback"`
	Media    *remoteStateMedia `json:"media,omitempty"`
	// PositionMs avance à Rate depuis la publication (voir age_ms).
	PositionMs int64   `json:"position_ms"`
	DurationMs int64   `json:"duration_ms"`
	Rate       float64 `json:"rate"`
	// SkipIntro : le bouton « Passer l'intro » est affiché.
	SkipIntro bool `json:"skip_intro"`
	// SkipRecap : ce bouton saute le récap, pas l'intro.
	SkipRecap       bool                `json:"skip_recap,omitempty"`
	NextEpisode     *remoteStateEpisode `json:"next_episode,omitempty"`
	PreviousEpisode *remoteStateEpisode `json:"previous_episode,omitempty"`
	Audio           []remoteStateTrack  `json:"audio"`
	Subtitles       []remoteStateTrack  `json:"subtitles"`
	// Prompt : la question affichée (remotecast.Prompt*), vide sinon.
	Prompt        string `json:"prompt"`
	PromptSeconds int    `json:"prompt_seconds"`
	// Settings : la qualité, la vitesse, le cadrage, la minuterie ; chacun au
	// plus une fois, absent quand le lecteur ne le propose pas.
	Settings []remoteStateSetting `json:"settings,omitempty"`
}

type remoteStateResponse struct {
	// Version : à redonner en since pour attendre la suivante.
	Version   int64 `json:"version"`
	Reachable bool  `json:"reachable"`
	// OtherProfile : l'appareil affiche une autre personne, et son état ne
	// se dit pas.
	OtherProfile bool `json:"other_profile"`
	// AgeMs : depuis quand l'état a été publié, pour avancer la position sans
	// dépendre de l'heure des appareils.
	AgeMs int64        `json:"age_ms"`
	State *RemoteState `json:"state,omitempty"`
}

var errRemoteState = errors.New("invalid remote state")

func shortText(s string) bool { return utf8.RuneCountInString(s) <= maxRemoteTextRunes }

// validRemoteTracks vérifie une liste de pistes : au plus une choisie.
func validRemoteTracks(tracks []remoteStateTrack) bool {
	if len(tracks) > maxRemoteTracks {
		return false
	}
	selected := 0
	for _, t := range tracks {
		if !remotecast.ValidTrack(t.ID) || !shortText(t.Label) || !shortText(t.Detail) {
			return false
		}
		if t.Selected {
			selected++
		}
	}
	return selected <= 1
}

// validRemoteSettings vérifie les réglages : connus, chacun une fois.
func validRemoteSettings(settings []remoteStateSetting) bool {
	seen := map[string]bool{}
	for _, setting := range settings {
		if !remotecast.ValidSetting(setting.Key) || seen[setting.Key] || !validRemoteTracks(setting.Choices) {
			return false
		}
		seen[setting.Key] = true
	}
	return true
}

func validRemoteEpisode(e *remoteStateEpisode) bool {
	return e == nil || (e.ID > 0 && shortText(e.Title))
}

// validate refuse un état qu'une télécommande ne saurait pas montrer.
func (s *RemoteState) validate() error {
	switch s.Playback {
	case remotePlaybackIdle:
		// Rien en lecture : rien d'autre ne compte.
		*s = RemoteState{Playback: remotePlaybackIdle}
		return nil
	case remotePlaybackStarting, remotePlaybackPlaying, remotePlaybackPaused, remotePlaybackBuffering:
	default:
		return errRemoteState
	}
	m := s.Media
	if m == nil || m.ID <= 0 || !shortText(m.Title) || !shortText(m.ShowTitle) ||
		m.Season < 0 || m.Episode < 0 || len(m.PosterURL) > maxRemoteURLBytes || len(m.BackdropURL) > maxRemoteURLBytes {
		return errRemoteState
	}
	if s.PositionMs < 0 || s.PositionMs > maxRemoteMs || s.DurationMs < 0 || s.DurationMs > maxRemoteMs ||
		s.Rate < 0 || s.Rate > maxRemoteRate {
		return errRemoteState
	}
	if !validRemoteEpisode(s.NextEpisode) || !validRemoteEpisode(s.PreviousEpisode) ||
		!validRemoteTracks(s.Audio) || !validRemoteTracks(s.Subtitles) || !validRemoteSettings(s.Settings) {
		return errRemoteState
	}
	if s.Prompt == "" {
		s.PromptSeconds = 0
	} else if !remotecast.ValidPrompt(s.Prompt) || s.PromptSeconds < 0 || s.PromptSeconds > maxPromptSeconds {
		return errRemoteState
	}
	return nil
}

// PublishRemoteState remplace l'état que cet appareil montre à ses
// télécommandes (PUT /api/me/remote/state).
func PublishRemoteState(w http.ResponseWriter, r *http.Request, _ httprouter.Params, userID int) {
	var state RemoteState
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, maxRemoteStateBytes)).Decode(&state) != nil ||
		state.validate() != nil {
		writeJSONError(w, http.StatusBadRequest, "État de lecture invalide")
		return
	}
	payload, err := json.Marshal(state)
	if err != nil {
		log.Printf("PublishRemoteState: encode: %v", err)
		writeJSONError(w, http.StatusInternalServerError, "Erreur interne du serveur")
		return
	}
	remoteInbox.Publish(sessionKey(bearerToken(r)), userID, payload)
	w.WriteHeader(http.StatusNoContent)
}

// WaitRemoteDeviceState attend l'état suivant d'un appareil du compte
// (GET /api/me/remote/devices/:id/state?since=V). Sans since, la réponse est
// immédiate.
func WaitRemoteDeviceState(w http.ResponseWriter, r *http.Request, ps httprouter.Params, userID int) {
	device, err := ownRemoteDeviceByID(userID, bearerToken(r), ps.ByName("id"))
	if err != nil {
		writeRemoteDeviceError(w, "WaitRemoteDeviceState", err)
		return
	}
	since := int64(-1)
	if raw := r.URL.Query().Get("since"); raw != "" {
		if since, err = strconv.ParseInt(raw, 10, 64); err != nil {
			writeJSONError(w, http.StatusBadRequest, "Paramètre « since » invalide")
			return
		}
	}
	snap := remoteInbox.WaitState(r.Context(), device.key, userID, since)
	if r.Context().Err() != nil {
		return
	}
	out := remoteStateResponse{
		Version:      snap.Version,
		Reachable:    snap.Reachable,
		OtherProfile: snap.Reachable && !snap.Shown,
		AgeMs:        snap.Age.Milliseconds(),
	}
	if snap.Payload != nil {
		var state RemoteState
		if err := json.Unmarshal(snap.Payload, &state); err != nil {
			// Écrit par PublishRemoteState après validation : ne devrait
			// jamais arriver. La télécommande montre alors « rien en lecture ».
			log.Printf("WaitRemoteDeviceState: decode: %v", err)
		} else {
			out.State = &state
		}
	}
	writeRemoteJSON(w, out)
}

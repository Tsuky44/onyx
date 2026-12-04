package remotecast

import (
	"errors"
	"regexp"
)

// Les actions qu'un appareil sait exécuter. Chacune fait le même geste que la
// touche du lecteur qui porte ce nom.
const (
	ActionPlay   = "play"
	ActionPause  = "pause"
	ActionResume = "resume"
	ActionSeek   = "seek"
	ActionStop   = "stop"
	// ActionSeekBy : ±10 s. Relatif, pour que trois appuis rapides fassent
	// bien trente secondes, quelle que soit la position que le téléphone croit
	// connaître.
	ActionSeekBy          = "seek_by"
	ActionSkipIntro       = "skip_intro"
	ActionNextEpisode     = "next_episode"
	ActionPreviousEpisode = "previous_episode"
	ActionSetAudio        = "set_audio"
	ActionSetSubtitle     = "set_subtitle"
	// ActionAnswer répond à la question que le lecteur affiche.
	ActionAnswer = "answer"
	// ActionSetSetting change un réglage du lecteur (Setting*) pour l'un des
	// choix que l'état de l'appareil annonce (Track porte son identifiant).
	ActionSetSetting = "set_setting"
)

// Les réglages du lecteur qu'un téléphone change, ceux du menu à roue crantée
// hors pistes : la qualité, la vitesse, le cadrage de l'image et la minuterie
// de veille.
const (
	SettingQuality = "quality"
	SettingSpeed   = "speed"
	SettingDisplay = "display"
	SettingSleep   = "sleep"
)

// Les questions qu'un lecteur peut poser, et auxquelles le téléphone répond.
const (
	// PromptStillWatching : « Vous regardez encore ? » (ADR-0045).
	PromptStillWatching = "still_watching"
	// PromptLanguageGap : l'épisode suivant n'a pas la langue écoutée.
	PromptLanguageGap = "language_gap"
	// PromptNextUp : le compte à rebours de l'épisode suivant.
	PromptNextUp = "next_up"
)

const (
	// MaxSeekBy borne un pas relatif : au-delà, c'est la barre de temps.
	MaxSeekBy = 600
	// maxPosition borne une position absolue : sept jours.
	maxPosition = 7 * 24 * 3600
)

// ErrInvalid : une commande que l'appareil ne saurait pas suivre.
var ErrInvalid = errors.New("invalid command")

// trackID est la forme des identifiants de piste que les lecteurs annoncent :
// courts, sans espace, sans rien qu'on afficherait.
var trackID = regexp.MustCompile(`^[A-Za-z0-9._:-]{1,64}$`)

// ValidTrack dit si id peut nommer une piste. Vide n'en nomme aucune.
func ValidTrack(id string) bool { return trackID.MatchString(id) }

// ValidPrompt dit si kind est une question qu'un lecteur pose.
func ValidPrompt(kind string) bool {
	switch kind {
	case PromptStillWatching, PromptLanguageGap, PromptNextUp:
		return true
	}
	return false
}

// ValidSetting dit si key est un réglage qu'un lecteur annonce.
func ValidSetting(key string) bool {
	switch key {
	case SettingQuality, SettingSpeed, SettingDisplay, SettingSleep:
		return true
	}
	return false
}

// Validate vérifie une commande et efface les champs que son action n'utilise
// pas : l'appareil ne reçoit que ce qui le concerne.
func Validate(cmd Command) (Command, error) {
	out := Command{Action: cmd.Action, From: cmd.From}
	switch cmd.Action {
	case ActionPlay:
		if cmd.MediaID <= 0 || cmd.Position < 0 || cmd.Position > maxPosition {
			return Command{}, ErrInvalid
		}
		out.MediaID, out.Position, out.FromStart = cmd.MediaID, cmd.Position, cmd.FromStart
	case ActionSeek:
		if cmd.Position < 0 || cmd.Position > maxPosition {
			return Command{}, ErrInvalid
		}
		out.Position = cmd.Position
	case ActionSeekBy:
		if cmd.Delta == 0 || cmd.Delta < -MaxSeekBy || cmd.Delta > MaxSeekBy {
			return Command{}, ErrInvalid
		}
		out.Delta = cmd.Delta
	case ActionSetAudio:
		if !ValidTrack(cmd.Track) {
			return Command{}, ErrInvalid
		}
		out.Track = cmd.Track
	case ActionSetSubtitle:
		if cmd.Track != "" && !ValidTrack(cmd.Track) {
			return Command{}, ErrInvalid
		}
		out.Track = cmd.Track
	case ActionAnswer:
		if !ValidPrompt(cmd.Prompt) {
			return Command{}, ErrInvalid
		}
		out.Prompt, out.Accept = cmd.Prompt, cmd.Accept
	case ActionSetSetting:
		if !ValidSetting(cmd.Setting) || !ValidTrack(cmd.Track) {
			return Command{}, ErrInvalid
		}
		out.Setting, out.Track = cmd.Setting, cmd.Track
	case ActionPause, ActionResume, ActionStop, ActionSkipIntro,
		ActionNextEpisode, ActionPreviousEpisode:
	default:
		return Command{}, ErrInvalid
	}
	return out, nil
}

package models

// L'assistant de liste (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).

// ListAssistantTitle est un titre proposé par l'assistant, déjà reconnu par
// TMDB.
type ListAssistantTitle struct {
	TMDBID int `json:"tmdb_id"`
	// MediaType : "movie" ou "show", comme un élément de liste.
	MediaType string `json:"media_type"`
	// SeasonNumber : la proposition est cette saison de la série, absent pour
	// le titre entier. À renvoyer tel quel à l'ajout.
	SeasonNumber int    `json:"season_number,omitempty"`
	Title        string `json:"title"`
	ReleaseDate  string `json:"release_date"`
	// PosterPath est le chemin TMDB de l'affiche ("/abc.jpg"), vide sans
	// affiche : c'est ce que l'ajout à une liste attend en retour.
	PosterPath string `json:"poster_path"`
	// MediaID est la fiche du serveur qui porte ce titre, 0 quand il ne l'a
	// pas. Pour une saison : la fiche de la série, quand le serveur a au
	// moins un épisode de cette saison.
	MediaID int `json:"media_id"`
	// InList : la liste contient déjà ce titre.
	InList bool `json:"in_list"`
	// ReplacesSeries : c'est une saison d'une série que la liste contient
	// entière. L'ajouter avec "replace_series" retire la série.
	ReplacesSeries bool `json:"replaces_series,omitempty"`
}

// ListAssistantSection est une catégorie de la proposition ; un nom vide range
// ses titres hors catégorie.
type ListAssistantSection struct {
	Name   string               `json:"name"`
	Titles []ListAssistantTitle `json:"titles"`
}

// ListAssistantAnswer est la réponse de l'assistant à une demande.
type ListAssistantAnswer struct {
	Reply    string                 `json:"reply"`
	Sections []ListAssistantSection `json:"sections"`
	// Context est le tour de l'assistant à renvoyer avec la demande suivante,
	// pour qu'une retouche parte de cette proposition.
	Context string `json:"context"`
	// Unresolved compte les titres proposés que TMDB ne connaît pas, écartés.
	Unresolved int `json:"unresolved"`
	// Remaining : les demandes qu'il reste au compte aujourd'hui.
	Remaining int `json:"remaining"`
}

// ListAssistantAccess dit à un compte s'il peut parler à l'assistant.
type ListAssistantAccess struct {
	Available  bool `json:"available"`
	DailyLimit int  `json:"daily_limit"`
	Remaining  int  `json:"remaining"`
}

// ListAssistantStatus est l'état en direct des services de l'assistant, dans
// l'ordre du classement (GET /api/settings/list-assistant/status).
type ListAssistantStatus struct {
	Enabled bool `json:"enabled"`
	// Active : le service qui répondrait à la prochaine demande, vide s'il n'y
	// en a aucun.
	Active   string                       `json:"active"`
	Services []ListAssistantServiceStatus `json:"services"`
}

// ListAssistantModelUsage est le total des réponses d'un modèle. Model est
// vide pour un service sans choix de modèle.
type ListAssistantModelUsage struct {
	Model   string `json:"model"`
	Answers int    `json:"answers"`
}

// ListAssistantServiceStatus est l'état d'un service.
type ListAssistantServiceStatus struct {
	Provider string `json:"provider"`
	// State : "active", "ready", "resting", "no_key" ou "disabled".
	State string `json:"state"`
	// Reason, quand il se repose : "quota", "spacing", "refused", "model",
	// "timeout", "down" ou "unreachable" (listassistant.Rest*).
	Reason            string `json:"reason,omitempty"`
	RetryAfterSeconds int    `json:"retry_after_seconds,omitempty"`
	RequestsToday     int    `json:"requests_today"`
	// AnswersTotal : ses réponses depuis toujours, tous modèles confondus ;
	// Models : le détail par modèle, du plus utilisé au moins utilisé.
	AnswersTotal int                       `json:"answers_total"`
	Models       []ListAssistantModelUsage `json:"models"`
	// LastAnswerAt : sa dernière réponse depuis le démarrage du serveur
	// (RFC 3339), vide s'il n'a pas répondu.
	LastAnswerAt string `json:"last_answer_at,omitempty"`
	// LastError : la cause de son dernier échec depuis sa dernière réponse
	// (listassistant.Cause*), vide s'il n'a pas échoué depuis. Détail : le
	// code HTTP et le message du fournisseur ; At : quand (RFC 3339).
	LastError       string `json:"last_error,omitempty"`
	LastErrorDetail string `json:"last_error_detail,omitempty"`
	LastErrorAt     string `json:"last_error_at,omitempty"`
}

// RecommendationAnswer est ce que l'assistant recommande de regarder
// (POST /api/assistant/recommendations).
type RecommendationAnswer struct {
	Reply string `json:"reply"`
	// Titles : du plus recommandé au moins recommandé, chacun reconnu par
	// TMDB. MediaID dit ceux que le serveur a.
	Titles []ListAssistantTitle `json:"titles"`
	// Context est le tour de l'assistant à renvoyer avec la demande suivante.
	Context string `json:"context"`
	// ServerOnly : la demande s'en tenait au serveur ; Titles n'a que ce qu'il
	// a, et NotOnServer compte les titres écartés pour cela.
	ServerOnly  bool `json:"server_only"`
	NotOnServer int  `json:"not_on_server"`
	// Unresolved compte les titres cités que TMDB ne connaît pas, écartés.
	Unresolved int `json:"unresolved"`
	// AlreadySeen compte les titres du serveur que le compte a déjà regardés,
	// écartés.
	AlreadySeen int `json:"already_seen"`
	// Remaining : les demandes qu'il reste au compte aujourd'hui.
	Remaining int `json:"remaining"`
}

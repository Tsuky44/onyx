package models

// L'assistant de liste (ADR 2026-12-07-fytroz-un-assistant-compose-une-liste).

// ListAssistantTitle est un titre proposé par l'assistant, déjà reconnu par
// TMDB.
type ListAssistantTitle struct {
	TMDBID int `json:"tmdb_id"`
	// MediaType : "movie" ou "show", comme un élément de liste.
	MediaType   string `json:"media_type"`
	Title       string `json:"title"`
	ReleaseDate string `json:"release_date"`
	// PosterPath est le chemin TMDB de l'affiche ("/abc.jpg"), vide sans
	// affiche : c'est ce que l'ajout à une liste attend en retour.
	PosterPath string `json:"poster_path"`
	// MediaID est la fiche du serveur qui porte ce titre, 0 quand il ne l'a
	// pas.
	MediaID int `json:"media_id"`
	// InList : la liste contient déjà ce titre.
	InList bool `json:"in_list"`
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

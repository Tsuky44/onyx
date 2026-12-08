package handlers

import (
	"encoding/json"
	"log"

	"project-player/server/episodeorder"
	"project-player/server/indexer"
	"project-player/server/mediahub"
)

// L'ordre d'épisodes d'une série, tel que MediaHub le choisit (ADR
// 2026-12-08-tsuky-decoupage-des-saisons-choisi-par-mediahub). MediaHub
// découpe les saisons comme les plateformes (Blue Box : 25 + 12 et non 37),
// sorraa nomme les fichiers dans ce découpage, et Onyx affiche, demande et
// lit la bibliothèque dans le même.

// rememberEpisodeOrder enregistre l'ordre d'une série et, quand il change,
// relit chez TMDB les épisodes déjà indexés : un fichier S02E05 de Blue Box
// indexé dans l'ordre de diffusion n'avait ni titre ni fiche.
func rememberEpisodeOrder(tmdbID int, groupID, source, from string) {
	changed, err := episodeorder.Set(tmdbID, groupID, source)
	if err != nil {
		log.Printf("%s: %v", from, err)
		return
	}
	if changed {
		log.Printf("%s: tv %d suit maintenant l'ordre d'épisodes %q", from, tmdbID, groupID)
		indexer.RefreshShowEpisodeOrder(tmdbID)
	}
}

// applyMediaHubEpisodeOrder retient l'ordre qu'une disponibilité annonce.
// Relu à chaque disponibilité, et non plus seulement au webhook
// media.imported : un message perdu laissait la série dans l'ordre de
// diffusion pour toujours. Un MediaHub d'avant le champ ne dit rien, et
// l'ordre déjà connu reste.
func applyMediaHubEpisodeOrder(tmdbID int, mediaType string, availability *mediahub.Availability) {
	if mediaType != "tv" || tmdbID <= 0 || availability == nil || availability.EpisodeOrder == nil {
		return
	}
	rememberEpisodeOrder(tmdbID, availability.EpisodeOrder.GroupID, episodeorder.SourceMediaHub, "MediaHub")
}

// withEpisodeGroup ajoute à une demande de série l'ordre dans lequel la fiche
// a numéroté ses saisons : « saison 2 » de Blue Box n'existe que dans le
// groupe « Seasons », et MediaHub doit le savoir pour demander les bons
// épisodes. Rien n'est ajouté pour l'ordre de diffusion, ni quand l'app a
// déjà dit l'ordre : le corps part alors tel qu'il est venu.
func withEpisodeGroup(body []byte) []byte {
	var fields map[string]json.RawMessage
	if json.Unmarshal(body, &fields) != nil {
		return body
	}
	if _, sent := fields["episodeGroupId"]; sent {
		return body
	}
	var asked struct {
		TMDBID    int    `json:"tmdbId"`
		MediaType string `json:"mediaType"`
	}
	if json.Unmarshal(body, &asked) != nil || asked.MediaType != "tv" || asked.TMDBID <= 0 {
		return body
	}
	groupID, err := episodeorder.StoredGroup(asked.TMDBID)
	if err != nil {
		// Sans l'ordre, la demande part comme avant ce champ : MediaHub
		// numérote alors dans l'ordre qu'il a choisi, le même que la fiche
		// dans presque tous les cas.
		log.Printf("MediaHubRequest: %v", err)
		return body
	}
	if groupID == "" {
		return body
	}
	encoded, err := json.Marshal(groupID)
	if err != nil {
		return body
	}
	fields["episodeGroupId"] = encoded
	out, err := json.Marshal(fields)
	if err != nil {
		return body
	}
	return out
}

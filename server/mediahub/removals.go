package mediahub

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
)

// Removal dit ce que MediaHub a oublié d'un titre qu'Onyx va supprimer du
// disque (ADR-0115) : Manager est « sorraa » ou « arr » (Radarr/Sonarr).
type Removal struct {
	Manager         string `json:"manager"`
	ManagerRemoved  bool   `json:"managerRemoved"`
	RequestsRemoved int    `json:"requestsRemoved"`
}

type removalBody struct {
	TMDBID    int    `json:"tmdbId"`
	MediaType string `json:"mediaType"`
	Season    *int   `json:"season,omitempty"`
}

// ForgetMedia demande à MediaHub de retirer le titre (ou la saison season) de
// son gestionnaire de téléchargement, qui en efface les fichiers, et d'en
// supprimer les demandes. mediaType est « movie » ou « tv ». OnyxHub n'a pas
// cette fonction : ErrUnsupported. Un échec dont on ignore l'issue est une
// ErrUnconfirmed.
func (c Client) ForgetMedia(ctx context.Context, as Account, tmdbID int, mediaType string, season *int) (Removal, error) {
	dialect, err := c.dialect(ctx)
	if err != nil {
		return Removal{}, err
	}
	if dialect == DialectSeerr {
		return c.seerrForget(ctx, as, tmdbID, mediaType, season)
	}
	return c.postRemoval(ctx, dialect, as, "/library/removals", removalBody{TMDBID: tmdbID, MediaType: mediaType, Season: season})
}

// ForgetRequests demande à MediaHub de ne supprimer que les demandes : le
// gestionnaire garde le titre, comme quand « Arrêter le suivi » est décochée
// dans MediaHub. Une route à part : un MediaHub qui ne la connaît pas répond
// 404, là où il ignorerait un champ et retirerait le titre quand même.
func (c Client) ForgetRequests(ctx context.Context, as Account, tmdbID int, mediaType string, season *int) (Removal, error) {
	dialect, err := c.dialect(ctx)
	if err != nil {
		return Removal{}, err
	}
	return c.postRemoval(ctx, dialect, as, "/library/removals/requests", removalBody{TMDBID: tmdbID, MediaType: mediaType, Season: season})
}

func (c Client) postRemoval(ctx context.Context, dialect Dialect, as Account, path string, target removalBody) (Removal, error) {
	if dialect != DialectV1 {
		return Removal{}, ErrUnsupported
	}
	body, err := json.Marshal(target)
	if err != nil {
		return Removal{}, fmt.Errorf("mediahub: encode removal: %w", err)
	}
	traced, sent := traceRemoval(ctx)
	raw, err := c.call(traced, http.MethodPost, V1Path+path, as, nil, body)
	if err != nil {
		return Removal{}, removalFailure(err, sent())
	}
	var removal Removal
	if err := json.Unmarshal(raw, &removal); err != nil {
		// Une réponse 2xx illisible : le titre est sans doute retiré.
		return Removal{}, fmt.Errorf("%w: decode removal: %w", ErrUnconfirmed, err)
	}
	// MediaHub nomme toujours le gestionnaire. Une réponse qui ne le fait pas
	// n'est pas la sienne (page d'accueil d'un proxy, autre service) : y lire un
	// retrait ferait effacer un titre encore suivi.
	if removal.Manager == "" {
		return Removal{}, fmt.Errorf("%w: removal names no manager", ErrUnconfirmed)
	}
	return removal, nil
}

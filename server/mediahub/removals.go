package mediahub

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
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

// keepTrackingFeature est la fonction du ping qui annonce ForgetRequests.
const keepTrackingFeature = "removal-keep-tracking"

// ForgetMedia demande à MediaHub de retirer le titre (ou la saison season) de
// son gestionnaire de téléchargement, qui en efface les fichiers, et d'en
// supprimer les demandes. mediaType est « movie » ou « tv ». OnyxHub n'a pas
// cette fonction : ErrUnsupported.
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
	raw, err := c.call(ctx, http.MethodPost, V1Path+path, as, nil, body)
	if err != nil {
		return Removal{}, err
	}
	var removal Removal
	if err := json.Unmarshal(raw, &removal); err != nil {
		return Removal{}, fmt.Errorf("mediahub: decode removal: %w", err)
	}
	return removal, nil
}

// KeepsTracking dit si le compagnon sait supprimer les demandes d'un titre
// sans le retirer de son gestionnaire (ForgetRequests). Faux dans le doute :
// la suppression ordinaire marche avec tous.
func (c Client) KeepsTracking(ctx context.Context, as Account) bool {
	dialect, err := c.dialect(ctx)
	if err != nil || dialect != DialectV1 {
		return false
	}
	ping, err := c.Ping(ctx, as)
	return err == nil && slices.Contains(ping.Features, keepTrackingFeature)
}

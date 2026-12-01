package mediahub

import (
	"context"
	"net/http"
	"strconv"
)

// Le suivi d'une release, tel que MediaHub le lit chez sorraa et le range sur
// le parcours à quatre étapes : demandé, téléchargement, import, disponible.
//
// Avant ces types, Onyx ne recevait qu'un téléchargement résumé (un seul
// pourcentage pour toutes les releases d'un titre) et un tiers de ce que
// sorraa sait d'un import. Onyx ne calcule rien : MediaHub décide de l'étape
// et de son état, le serveur relaie, l'app dessine. Les nombres sont bruts
// (octets, secondes), l'app les met en forme dans sa langue. Le format est
// épinglé par contract/mediahub/progress.json.

// Transfer est une release en route (`transfers` de GET /progress/:tmdbId).
type Transfer struct {
	ID          int    `json:"id"`
	ReleaseName string `json:"releaseName"`
	// Season et Episode : ce que la release vise ; nil pour un film ou un
	// titre entier.
	Season  *int `json:"season"`
	Episode *int `json:"episode"`
	// Stage est l'étape fine de sorraa : sent, queued, downloading, stalled,
	// paused, import_waiting, importing, import_retrying, import_unplanned,
	// import_failed, failed, missing.
	Stage string `json:"stage"`
	// Step est l'étape du parcours où en est la release : download ou import.
	Step string `json:"step"`
	// State dit comment va cette étape : active, waiting, stuck, failed.
	State string `json:"state"`
	// Progress : 0 à 100, l'avancement de l'étape en cours.
	Progress float64 `json:"progress"`
	// Message : pourquoi la release a échoué ou disparu.
	Message  *string          `json:"message"`
	Download TransferDownload `json:"download"`
	// Import n'existe qu'à l'étape import.
	Import *TransferImport `json:"import"`
}

// TransferDownload est ce que le client de téléchargement dit de la release.
type TransferDownload struct {
	Progress float64 `json:"progress"`
	Size     int64   `json:"size"`
	SizeLeft int64   `json:"sizeLeft"`
	// Speed : octets par seconde.
	Speed      int64   `json:"speed"`
	ETASeconds *int    `json:"etaSeconds"`
	Client     *string `json:"client"`
	// ClientDetail : metadata, checking, allocating, moving, error.
	ClientDetail *string `json:"clientDetail"`
	Indexer      *string `json:"indexer"`
	Protocol     *string `json:"protocol"`
	Seeds        *int    `json:"seeds"`
	SwarmSeeds   *int    `json:"swarmSeeds"`
	Peers        *int    `json:"peers"`
	// Availability : part de la release que les pairs connectés détiennent.
	Availability   *float64 `json:"availability"`
	GrabbedAt      *string  `json:"grabbedAt"`
	StatusSince    *string  `json:"statusSince"`
	LastActivityAt *string  `json:"lastActivityAt"`
}

// TransferImport est la copie de la release dans la bibliothèque.
type TransferImport struct {
	// State : running, waiting, retrying ; nil quand rien n'est prévu.
	State *string `json:"state"`
	// Step : preparing, copying, flushing, finishing.
	Step      *string `json:"step"`
	Progress  float64 `json:"progress"`
	Files     int     `json:"files"`
	FilesDone int     `json:"filesDone"`
	Bytes     int64   `json:"bytes"`
	BytesDone int64   `json:"bytesDone"`
	// Current est le fichier en cours de copie, CurrentProgress son
	// avancement de 0 à 100.
	Current         *string  `json:"current"`
	CurrentProgress *float64 `json:"currentProgress"`
	Speed           *int64   `json:"speed"`
	ETASeconds      *int     `json:"etaSeconds"`
	// IdleSeconds : depuis combien de temps rien ne s'écrit.
	IdleSeconds *int    `json:"idleSeconds"`
	Attempts    int     `json:"attempts"`
	NextTryAt   *string `json:"nextTryAt"`
	LastError   *string `json:"lastError"`
	// Failure est le code de l'échec chez sorraa (path_not_found, no_room…).
	Failure *string `json:"failure"`
}

// TransferSummary est le suivi d'un titre résumé en une étape, pour une ligne
// de liste (`transfer` d'une demande) : l'étape en cours, son état, son
// avancement de 0 à 100 et le nombre de releases en route.
type TransferSummary struct {
	Step     string  `json:"step"`
	State    string  `json:"state"`
	Progress float64 `json:"progress"`
	Count    int     `json:"count"`
}

// FinishedTransfer est une release arrivée dans la bibliothèque depuis peu
// (`finished` de GET /progress/:tmdbId). MediaHub la garde dix heures : la
// fiche montre encore ses quatre étapes franchies et le temps mis à chacune,
// au lieu de s'effacer dès que tout est là.
type FinishedTransfer struct {
	ID          int    `json:"id"`
	ReleaseName string `json:"releaseName"`
	Season      *int   `json:"season"`
	Episode     *int   `json:"episode"`
	// Size : en octets. Files : combien de fichiers l'import a placés.
	Size     int64   `json:"size"`
	Files    int     `json:"files"`
	Client   *string `json:"client"`
	Indexer  *string `json:"indexer"`
	Protocol *string `json:"protocol"`
	// Les quatre moments du parcours. RequestedAt manque sans demande connue,
	// DownloadedAt quand MediaHub n'a pas vu passer la fin du téléchargement.
	RequestedAt  *string       `json:"requestedAt"`
	GrabbedAt    *string       `json:"grabbedAt"`
	DownloadedAt *string       `json:"downloadedAt"`
	ImportedAt   string        `json:"importedAt"`
	Recap        TransferRecap `json:"recap"`
}

// TransferRecap est le temps mis à chaque étape, en secondes. MediaHub le
// calcule : l'app ne fait que le mettre en forme.
type TransferRecap struct {
	// WaitSeconds : de la demande à la prise d'une release.
	WaitSeconds *int `json:"waitSeconds"`
	// DownloadSeconds et ImportSeconds : nil ensemble quand la fin du
	// téléchargement n'est pas connue ; TransferSeconds les couvre alors.
	DownloadSeconds *int `json:"downloadSeconds"`
	ImportSeconds   *int `json:"importSeconds"`
	TransferSeconds int  `json:"transferSeconds"`
	// TotalSeconds : de la demande (à défaut, de la prise) à l'arrivée.
	TotalSeconds int `json:"totalSeconds"`
}

// ArrivalSummary est ce qui vient d'arriver d'un titre, résumé pour une ligne
// de liste (`arrived` d'une demande disponible) : combien de releases, l'heure
// de la dernière arrivée et le temps mis. MediaHub le rend dix heures ; la
// carte de « Mes demandes » garde ainsi son parcours franchi et ses durées au
// lieu de se réduire à « Disponible » à l'instant où le titre arrive. À
// plusieurs releases, Recap va de la première prise à la dernière arrivée,
// sans séparer téléchargement et import.
type ArrivalSummary struct {
	Count      int           `json:"count"`
	ImportedAt string        `json:"importedAt"`
	Recap      TransferRecap `json:"recap"`
}

// RetryImport relance l'import d'une release dont l'import a échoué, au nom
// du compte : MediaHub le remet en file chez sorraa et répond tout de suite,
// le suivi montre ensuite l'import tourner. transferID est l'ID d'un
// Transfer. L'erreur de MediaHub (403, 409 quand il n'y a rien à relancer…)
// remonte en *StatusError ; ErrUnsupported dit que le compagnon ne sait pas
// faire (OnyxHub, Seerr, un MediaHub plus ancien).
func (c Client) RetryImport(ctx context.Context, as Account, transferID int) error {
	dialect, err := c.dialect(ctx)
	if err != nil {
		return err
	}
	if dialect != DialectV1 {
		return ErrUnsupported
	}
	_, err = c.call(ctx, http.MethodPost, V1Path+"/transfers/"+strconv.Itoa(transferID)+"/import", as, nil, nil)
	if isRouteMissing(err) {
		return ErrUnsupported
	}
	return err
}

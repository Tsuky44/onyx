package handlers

import (
	"database/sql"
	"errors"
	"log"
	"time"

	"project-player/server/database"
	"project-player/server/mediahub"
	"project-player/server/notify"
)

// L'heure de fin d'une demande.
//
// Le compagnon dit quand finit l'étape en cours, pas quand le film sera là : un
// 4K de 57 Go se range encore un quart d'heure après son dernier octet reçu
// (vu le 2026-12-30). « Prêt vers » compte donc la suite, et se déduit de ce qui
// a déjà avancé quand le compagnon n'en dit rien.

// importRateKey garde la vitesse du dernier rangement, en octets par seconde.
// Sans elle, le rangement d'après compte pour rien : un lien physique ne prend
// pas de temps.
const importRateKey = "import_rate"

// outlook est ce qu'on prévoit d'une demande : nil quand rien ne le dit.
type outlook struct {
	// stage est la fin de l'étape en cours, ready celle de tout.
	stage, ready *time.Time
}

// outlookOf lit l'avancement des releases. rate : la vitesse d'un rangement, 0
// quand on n'en a jamais vu.
func outlookOf(kind notify.Kind, transfers []mediahub.Transfer, rate int64, now time.Time) outlook {
	var stage, after time.Duration
	known := false
	for _, transfer := range transfers {
		left, ok := time.Duration(0), false
		switch {
		case transfer.Step == "import":
			left, ok = importLeft(transfer, rate)
		case kind == notify.RequestImporting:
			continue
		default:
			left, ok = downloadLeft(transfer.Download, now)
			// Les rangements se suivent, un disque n'en écrit qu'un à la fois.
			after += atRate(transfer.Download.Size, rate)
		}
		if ok {
			known, stage = true, max(stage, left)
		}
	}
	if !known {
		return outlook{}
	}
	return outlookIn(stage, after, now)
}

func outlookIn(stage, after time.Duration, now time.Time) outlook {
	end, ready := now.Add(stage), now.Add(stage+after)
	return outlook{stage: &end, ready: &ready}
}

func downloadLeft(d mediahub.TransferDownload, now time.Time) (time.Duration, bool) {
	switch {
	case d.ETASeconds != nil && *d.ETASeconds > 0:
		return time.Duration(*d.ETASeconds) * time.Second, true
	case d.SizeLeft > 0 && d.Speed > 0:
		return atRate(d.SizeLeft, d.Speed), true
	case d.SizeLeft > 0 && d.Size > d.SizeLeft && d.GrabbedAt != nil:
		// Un creux de vitesse ne doit pas effacer l'heure : à l'allure moyenne.
		if since, err := time.Parse(time.RFC3339, *d.GrabbedAt); err == nil && now.After(since) {
			return scaled(now.Sub(since), d.SizeLeft, d.Size-d.SizeLeft), true
		}
	}
	return 0, false
}

func importLeft(t mediahub.Transfer, rate int64) (time.Duration, bool) {
	if t.Import == nil {
		return atRate(t.Download.Size, rate), rate > 0 && t.Download.Size > 0
	}
	if seconds := t.Import.ETASeconds; seconds != nil {
		return time.Duration(*seconds) * time.Second, true
	}
	size := t.Import.Bytes
	if size == 0 {
		size = t.Download.Size
	}
	if speed := t.Import.Speed; speed != nil && *speed > 0 {
		rate = *speed
	}
	return atRate(size-t.Import.BytesDone, rate), rate > 0 && size > 0
}

// atRate dit le temps que prennent ces octets, 0 sans vitesse.
func atRate(size, rate int64) time.Duration {
	if size <= 0 || rate <= 0 {
		return 0
	}
	return time.Duration(float64(size) / float64(rate) * float64(time.Second))
}

// scaled prolonge spent, le temps qu'a pris done, à ce qui reste.
func scaled(spent time.Duration, left, done int64) time.Duration {
	return time.Duration(float64(spent) * float64(left) / float64(done))
}

// importRate rend la vitesse du dernier rangement vu.
func importRate() int64 {
	var rate int64
	err := database.DB.QueryRow(`SELECT value FROM notification_state WHERE key = ?`, importRateKey).Scan(&rate)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		log.Printf("requests: vitesse des rangements illisible: %v", err)
	}
	return rate
}

// learnImportRate retient la vitesse d'un rangement en cours, si elle a changé
// d'un dixième.
func learnImportRate(transfers []mediahub.Transfer, known int64) {
	for _, transfer := range transfers {
		if transfer.Import == nil || transfer.Import.Speed == nil || *transfer.Import.Speed <= 0 {
			continue
		}
		rate := *transfer.Import.Speed
		if gap := rate - known; max(gap, -gap)*10 < known {
			return
		}
		if _, err := database.DB.Exec(`INSERT INTO notification_state (key, value) VALUES (?1, ?2)
			ON CONFLICT (key) DO UPDATE SET value = excluded.value`, importRateKey, rate); err != nil {
			log.Printf("requests: vitesse du rangement non notée: %v", err)
		}
		return
	}
}

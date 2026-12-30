package push

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"fmt"
)

// Le titre et le parcours d'une demande de la carte commune, chiffrés pour
// l'extension qui la dessine.
//
// iOS refuse le trousseau à cette extension pendant qu'elle dessine : elle ne
// peut pas ouvrir ce que ferme webpush.Seal. Sa clé, tirée de celle de
// l'abonnement, est donc à part : l'app la range dans le dossier que ses
// extensions partagent (LiveShelf.swift), et les notifications gardent la leur.

const (
	// maxLiveTitle : quatre demandes tiennent dans les 3 072 octets du relais.
	maxLiveTitle = 330
	maxTitleRune = 60
)

type liveTitle struct {
	Title string `json:"t"`
	// Steps : le nom de chaque étape, et son heure quand elle est passée.
	Steps [][2]string `json:"s,omitempty"`
	// End : voir LiveCard.StageEnd. Ici et non à côté de l'heure d'arrivée : le
	// relais ne laisse passer que les champs qu'il connaît.
	End *int64 `json:"e,omitempty"`
}

func shortTitle(title string) string {
	if runes := []rune(title); len(runes) > maxTitleRune {
		return string(runes[:maxTitleRune]) + "…"
	}
	return title
}

// sealTitle écrit la carte d'une demande pour ce téléphone. alone : elle est
// seule, il y a la place de son parcours.
func sealTitle(auth string, card LiveCard, alone bool) (string, error) {
	title := liveTitle{Title: shortTitle(card.Title), End: card.StageEnd}
	if alone {
		for _, step := range card.Steps {
			title.Steps = append(title.Steps, [2]string{step.Label, step.At})
		}
	}
	plain, err := json.Marshal(title)
	if err == nil && len(plain) > maxLiveTitle {
		title.Steps = nil
		plain, err = json.Marshal(title)
	}
	if err != nil {
		return "", fmt.Errorf("push: encode live title: %w", err)
	}
	key := hmac.New(sha256.New, []byte(auth))
	key.Write([]byte("live card"))
	block, err := aes.NewCipher(key.Sum(nil))
	if err != nil {
		return "", fmt.Errorf("push: live title key: %w", err)
	}
	sealer, err := cipher.NewGCMWithRandomNonce(block)
	if err != nil {
		return "", fmt.Errorf("push: live title key: %w", err)
	}
	return base64.RawURLEncoding.EncodeToString(sealer.Seal(nil, nil, plain, nil)), nil
}

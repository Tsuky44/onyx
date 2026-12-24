package webpush

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
)

const (
	recordSize = 4096
	saltSize   = 16
	tagSize    = 16
	// headerSize : le sel, la taille d’enregistrement, la longueur de la clé et
	// la clé (RFC 8188, 2.1).
	headerSize = saltSize + 4 + 1 + 65
)

// MaxPayload est le plus long message qui tienne dans les 4 096 octets qu’un
// service de push accepte, une fois chiffré.
const MaxPayload = recordSize - headerSize - 1 - tagSize

// encrypt chiffre payload pour l’appareil seul (RFC 8291, contenu aes128gcm).
func encrypt(to Subscription, payload []byte) ([]byte, error) {
	ephemeral, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		return nil, fmt.Errorf("webpush: ephemeral key: %w", err)
	}
	salt := make([]byte, saltSize)
	if _, err := rand.Read(salt); err != nil {
		return nil, fmt.Errorf("webpush: salt: %w", err)
	}
	return encryptWith(to, payload, ephemeral, salt)
}

// encryptWith est encrypt avec son aléa donné, pour l’exemple de la RFC.
func encryptWith(to Subscription, payload []byte, ephemeral *ecdh.PrivateKey, salt []byte) ([]byte, error) {
	if len(payload) > MaxPayload {
		return nil, errors.New("webpush: payload too long")
	}
	device, secret, err := to.keys()
	if err != nil {
		return nil, err
	}
	shared, err := ephemeral.ECDH(device)
	if err != nil {
		return nil, fmt.Errorf("webpush: key agreement: %w", err)
	}
	sender := ephemeral.PublicKey().Bytes()

	info := "WebPush: info\x00" + string(device.Bytes()) + string(sender)
	material, err := hkdf.Key(sha256.New, shared, secret, info, 32)
	if err != nil {
		return nil, fmt.Errorf("webpush: derive: %w", err)
	}
	contentKey, err := hkdf.Key(sha256.New, material, salt, "Content-Encoding: aes128gcm\x00", 16)
	if err != nil {
		return nil, fmt.Errorf("webpush: derive content key: %w", err)
	}
	nonce, err := hkdf.Key(sha256.New, material, salt, "Content-Encoding: nonce\x00", 12)
	if err != nil {
		return nil, fmt.Errorf("webpush: derive nonce: %w", err)
	}
	block, err := aes.NewCipher(contentKey)
	if err != nil {
		return nil, fmt.Errorf("webpush: cipher: %w", err)
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, fmt.Errorf("webpush: gcm: %w", err)
	}

	out := make([]byte, 0, headerSize+len(payload)+1+tagSize)
	out = append(out, salt...)
	out = binary.BigEndian.AppendUint32(out, recordSize)
	out = append(out, byte(len(sender)))
	out = append(out, sender...)
	// 2 marque le dernier enregistrement (RFC 8188, 2) ; il n’y en a qu’un.
	plain := append(append(make([]byte, 0, len(payload)+1), payload...), 2)
	return gcm.Seal(out, nonce, plain, nil), nil
}

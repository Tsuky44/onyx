// Package webpush envoie un message chiffré à un appareil par le Web Push
// standard (RFC 8030, 8291 et 8292), avec la seule bibliothèque standard.
//
// Le serveur signe ses envois avec une clé qu’il a générée lui-même : ni
// projet Firebase, ni clé de l’éditeur de l’app. Le service de push (Google,
// pour Android) voit une adresse, une taille et une heure, jamais le contenu.
// Voir l’ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone.
package webpush

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

var b64 = base64.RawURLEncoding

// contact dit au service de push qui a écrit le logiciel qui envoie (« sub »
// de la RFC 8292). L’adresse du projet, jamais celle du serveur.
const contact = "https://github.com/tsuky44/onyx"

// tokenLife : la RFC 8292 refuse un jeton de plus de 24 heures.
const tokenLife = 12 * time.Hour

// ErrGone : l’appareil n’existe plus à cette adresse. L’abonnement est à
// oublier.
var ErrGone = errors.New("webpush: subscription gone")

// StatusError est un refus du service de push.
type StatusError struct {
	Status int
	Detail string
}

func (e *StatusError) Error() string {
	return fmt.Sprintf("webpush: push service answered %d: %s", e.Status, e.Detail)
}

// Temporary dit si le même envoi peut réussir plus tard.
func (e *StatusError) Temporary() bool {
	return e.Status == http.StatusTooManyRequests || e.Status >= http.StatusInternalServerError
}

// Key est l’identité du serveur auprès des services de push (VAPID). Un
// appareil s’abonne pour une clé, et n’accepte ensuite d’envois que d’elle.
type Key struct {
	private *ecdsa.PrivateKey
	public  string
}

// NewKey tire une clé.
func NewKey() (*Key, error) {
	private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, fmt.Errorf("webpush: generate key: %w", err)
	}
	return wrapKey(private)
}

// ParseKey relit une clé rendue par Encode.
func ParseKey(encoded string) (*Key, error) {
	raw, err := decode(encoded)
	if err != nil {
		return nil, fmt.Errorf("webpush: decode key: %w", err)
	}
	private, err := ecdsa.ParseRawPrivateKey(elliptic.P256(), raw)
	if err != nil {
		return nil, fmt.Errorf("webpush: parse key: %w", err)
	}
	return wrapKey(private)
}

func wrapKey(private *ecdsa.PrivateKey) (*Key, error) {
	public, err := private.PublicKey.Bytes()
	if err != nil {
		return nil, fmt.Errorf("webpush: public key: %w", err)
	}
	return &Key{private: private, public: b64.EncodeToString(public)}, nil
}

// Encode rend la clé privée à garder.
func (k *Key) Encode() (string, error) {
	raw, err := k.private.Bytes()
	if err != nil {
		return "", fmt.Errorf("webpush: encode key: %w", err)
	}
	return b64.EncodeToString(raw), nil
}

// Public est la clé publique que l’appareil donne en s’abonnant.
func (k *Key) Public() string { return k.public }

// authorization est l’en-tête signé qui accompagne un envoi vers endpoint.
func (k *Key) authorization(endpoint *url.URL, now time.Time) (string, error) {
	claims, err := json.Marshal(struct {
		Audience string `json:"aud"`
		Expires  int64  `json:"exp"`
		Subject  string `json:"sub"`
	}{endpoint.Scheme + "://" + endpoint.Host, now.Add(tokenLife).Unix(), contact})
	if err != nil {
		return "", err
	}
	signed := b64.EncodeToString([]byte(`{"typ":"JWT","alg":"ES256"}`)) + "." + b64.EncodeToString(claims)
	digest := sha256.Sum256([]byte(signed))
	r, s, err := ecdsa.Sign(rand.Reader, k.private, digest[:])
	if err != nil {
		return "", fmt.Errorf("webpush: sign: %w", err)
	}
	signature := make([]byte, 64)
	r.FillBytes(signature[:32])
	s.FillBytes(signature[32:])
	return "vapid t=" + signed + "." + b64.EncodeToString(signature) + ", k=" + k.public, nil
}

// Subscription est ce qu’un appareil donne pour être joint : l’adresse où
// envoyer, et de quoi chiffrer pour lui seul.
type Subscription struct {
	Endpoint string
	P256DH   string
	Auth     string
}

// maxEndpoint : celles de Google font environ 200 caractères.
const maxEndpoint = 2048

// Check refuse un abonnement auquel on ne pourrait rien envoyer.
func (s Subscription) Check() error {
	if len(s.Endpoint) > maxEndpoint {
		return errors.New("webpush: endpoint too long")
	}
	endpoint, err := url.Parse(s.Endpoint)
	if err != nil || endpoint.Scheme != "https" || endpoint.Hostname() == "" || endpoint.User != nil {
		return errors.New("webpush: endpoint is not an https address")
	}
	_, _, err = s.keys()
	return err
}

func (s Subscription) keys() (*ecdh.PublicKey, []byte, error) {
	raw, err := decode(s.P256DH)
	if err != nil {
		return nil, nil, fmt.Errorf("webpush: decode p256dh: %w", err)
	}
	public, err := ecdh.P256().NewPublicKey(raw)
	if err != nil {
		return nil, nil, fmt.Errorf("webpush: p256dh: %w", err)
	}
	secret, err := decode(s.Auth)
	if err != nil || len(secret) != 16 {
		return nil, nil, errors.New("webpush: auth secret must be 16 bytes")
	}
	return public, secret, nil
}

// decode accepte le base64url avec ou sans bourrage.
func decode(text string) ([]byte, error) {
	return b64.DecodeString(strings.TrimRight(text, "="))
}

// Send chiffre payload pour l’appareil et le remet au service de push. ttl
// est le temps qu’il le garde pour un appareil éteint.
//
// urgent réveille un téléphone en veille. Google ne l’admet que pour un message
// suivi d’une notification visible.
//
// topic (RFC 8030, 5.4) nomme ce que le message remplace ; vide, il ne remplace
// rien. 32 caractères base64url au plus, que le service de push lit.
func (k *Key) Send(ctx context.Context, client *http.Client, to Subscription, payload []byte, ttl time.Duration, topic string, urgent bool) error {
	if err := to.Check(); err != nil {
		return err
	}
	body, err := encrypt(to, payload)
	if err != nil {
		return err
	}
	urgency := "normal"
	if urgent {
		urgency = "high"
	}
	return k.post(ctx, client, to.Endpoint, body, ttl, urgency, "aes128gcm", topic)
}

// SendOpen remet un contenu en clair, que le relais iPhone lit : iOS ne laisse
// aucune app déchiffrer l’état d’une activité en direct. N’y mettre que ce que
// tout le monde peut lire, ou un contenu fermé par Seal.
//
// urgent : à remettre tout de suite, quitte à réveiller le téléphone.
func (k *Key) SendOpen(ctx context.Context, client *http.Client, endpoint string, body []byte, ttl time.Duration, urgent bool) error {
	urgency := "low"
	if urgent {
		urgency = "high"
	}
	return k.post(ctx, client, endpoint, body, ttl, urgency, "", "")
}

// Seal ferme un contenu pour l’appareil seul, à glisser dans un envoi ouvert.
func Seal(to Subscription, payload []byte) ([]byte, error) { return encrypt(to, payload) }

func (k *Key) post(ctx context.Context, client *http.Client, address string, body []byte, ttl time.Duration, urgency, encoding, topic string) error {
	endpoint, err := url.Parse(address)
	if err != nil {
		return fmt.Errorf("webpush: endpoint: %w", err)
	}
	authorization, err := k.authorization(endpoint, time.Now())
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, address, bytes.NewReader(body))
	if err != nil {
		return fmt.Errorf("webpush: request: %w", err)
	}
	req.Header.Set("Authorization", authorization)
	req.Header.Set("Content-Type", "application/json")
	if encoding != "" {
		req.Header.Set("Content-Encoding", encoding)
		req.Header.Set("Content-Type", "application/octet-stream")
	}
	req.Header.Set("TTL", strconv.Itoa(int(ttl.Seconds())))
	req.Header.Set("Urgency", urgency)
	if topic != "" {
		req.Header.Set("Topic", topic)
	}

	resp, err := client.Do(req)
	if err != nil {
		// L’adresse vaut un secret : qui la connaît sait joindre l’appareil.
		// net/url la met en clair dans ses erreurs, donc dans le journal.
		var wrapped *url.Error
		if errors.As(err, &wrapped) {
			err = wrapped.Err
		}
		return fmt.Errorf("webpush: send to %s: %w", endpoint.Host, err)
	}
	defer resp.Body.Close()
	detail, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
	switch {
	case resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusGone:
		return ErrGone
	case resp.StatusCode < 200 || resp.StatusCode > 299:
		return &StatusError{Status: resp.StatusCode, Detail: strings.TrimSpace(string(detail))}
	}
	return nil
}

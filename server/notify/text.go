package notify

import (
	"strconv"
	"strings"
	"time"

	"project-player/server/i18n"
)

// Text est une phrase gardée sans langue : la cloche d'un compte se lit en
// français sur un appareil et en anglais sur un autre. Un seul des champs dit
// de quoi il s'agit.
type Text struct {
	// Key est la phrase française du dictionnaire (i18n), avec ses valeurs.
	Key  string `json:"k,omitempty"`
	Args []Text `json:"a,omitempty"`
	// Raw s'affiche tel quel : un titre, un nom.
	Raw string `json:"r,omitempty"`
	// Bytes est une taille.
	Bytes int64 `json:"b,omitempty"`
	// Clock est une heure du jour, dans le fuseau de la personne.
	Clock *time.Time `json:"c,omitempty"`
	// Spoken est un texte déjà écrit dans chaque langue : ce que Onyx compose
	// lui-même ailleurs, comme la raison d'une attente.
	Spoken map[string]string `json:"l,omitempty"`
	// Parts se suivent, séparées par Sep. Une partie vide disparaît.
	Parts []Text `json:"p,omitempty"`
	Sep   string `json:"s,omitempty"`
}

// Say est une phrase à traduire. Les valeurs sont des textes, des nombres ou
// des Text.
func Say(key string, args ...any) Text {
	t := Text{Key: key}
	for _, arg := range args {
		switch v := arg.(type) {
		case Text:
			t.Args = append(t.Args, v)
		case string:
			t.Args = append(t.Args, Raw(v))
		case int:
			t.Args = append(t.Args, Raw(strconv.Itoa(v)))
		default:
			// Une faute de programme, visible à l'écran plutôt que muette.
			t.Args = append(t.Args, Raw("?"))
		}
	}
	return t
}

// Raw est un texte sans traduction.
func Raw(s string) Text { return Text{Raw: s} }

// Size est une taille en octets.
func Size(bytes int64) Text { return Text{Bytes: bytes} }

// Clock est l'heure de at.
func Clock(at time.Time) Text { return Text{Clock: &at} }

// Join colle des parties avec sep.
func Join(sep string, parts ...Text) Text { return Text{Parts: parts, Sep: sep} }

// In rend le texte dans cette langue, les heures dans ce fuseau.
func (t Text) In(lang string, zone *time.Location) string {
	switch {
	case t.Key != "":
		args := make([]any, len(t.Args))
		for i, arg := range t.Args {
			args[i] = arg.In(lang, zone)
		}
		return i18n.T(lang, t.Key, args...)
	case t.Bytes > 0:
		return sizeIn(lang, t.Bytes)
	case t.Clock != nil:
		return t.Clock.In(zone).Format("15:04")
	case len(t.Spoken) > 0:
		if s, ok := t.Spoken[lang]; ok {
			return s
		}
		return t.Spoken[i18n.Default]
	case len(t.Parts) > 0:
		parts := make([]string, 0, len(t.Parts))
		for _, part := range t.Parts {
			if s := part.In(lang, zone); s != "" {
				parts = append(parts, s)
			}
		}
		return strings.Join(parts, t.Sep)
	}
	return t.Raw
}

// sizeIn écrit une taille comme l'app : « 9,1 Go » ou « 9.1 GB ».
func sizeIn(lang string, bytes int64) string {
	const mega, giga = 1 << 20, 1 << 30
	if bytes < giga {
		return i18n.T(lang, "{0} Mo", strconv.FormatInt(max(1, bytes/mega), 10))
	}
	number := strconv.FormatFloat(float64(bytes)/giga, 'f', 1, 64)
	if lang == i18n.Default {
		number = strings.Replace(number, ".", ",", 1)
	}
	return i18n.T(lang, "{0} Go", number)
}

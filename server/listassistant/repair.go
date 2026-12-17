package listassistant

import (
	"bytes"
	"encoding/json"
	"strconv"
	"strings"
)

// badAnswer nomme une réponse illisible par son début : de quoi comprendre,
// dans le journal, ce que le modèle a écrit à la place de l'objet.
func badAnswer(raw string) error {
	return &Failure{Kind: ErrBadAnswer, Detail: strconv.Quote(oneLine(raw, 300))}
}

// decodeDraft lit l'objet d'une réponse que le modèle a pu abîmer. Vu chez
// Pollinations sur une recommandation « d'après ce que j'ai regardé » : pour
// dire pourquoi, "reply" cite les séries vues entre guillemets droits non
// échappés (« comme tu as aimé "Dark" »), et tout l'objet devenait illisible.
// Dans l'ordre : l'objet tel quel, le premier objet suivi d'un texte qui
// contient lui aussi une accolade, l'objet aux chaînes réparées, puis une
// réponse coupée à la limite du service.
func decodeDraft(raw string) (Draft, bool) {
	start, end := strings.Index(raw, "{"), strings.LastIndex(raw, "}")
	if start < 0 || end <= start {
		return Draft{}, false
	}
	object := raw[start : end+1]
	repaired := repairStrings(object)
	for _, candidate := range []string{object, repaired} {
		var draft Draft
		if json.Unmarshal([]byte(candidate), &draft) == nil {
			return draft, true
		}
		if draft, ok := firstObject(candidate); ok {
			return draft, true
		}
	}
	for _, candidate := range []string{object, repaired} {
		if draft, ok := cutShort(candidate); ok {
			return draft, true
		}
	}
	return Draft{}, false
}

// firstObject lit le premier objet de text et ignore ce qui le suit.
func firstObject(text string) (Draft, bool) {
	var draft Draft
	if json.NewDecoder(strings.NewReader(text)).Decode(&draft) != nil {
		return Draft{}, false
	}
	return draft, true
}

// repairStrings échappe, dans les chaînes de l'objet, ce que le modèle y a
// laissé brut : un guillemet droit qui ne ferme pas la chaîne et un retour à
// la ligne. Un guillemet ferme la chaîne quand ce qui le suit est ce que le
// JSON attend après une valeur ou une clé : la fin, « } », « ] », une
// virgule suivie d'une clé ou d'un objet, ou deux-points suivis d'une valeur.
func repairStrings(object string) string {
	var out bytes.Buffer
	inString, escaped := false, false
	for i := 0; i < len(object); i++ {
		c := object[i]
		if !inString {
			out.WriteByte(c)
			inString = c == '"'
			continue
		}
		switch {
		case escaped:
			escaped = false
			out.WriteByte(c)
		case c == '\\':
			escaped = true
			out.WriteByte(c)
		case c == '\n':
			out.WriteString(`\n`)
		case c == '\r':
			out.WriteString(`\r`)
		case c == '\t':
			out.WriteString(`\t`)
		case c == '"' && closesString(object[i+1:]):
			inString = false
			out.WriteByte(c)
		case c == '"':
			out.WriteString(`\"`)
		default:
			out.WriteByte(c)
		}
	}
	return out.String()
}

func closesString(rest string) bool {
	rest = strings.TrimLeft(rest, " \t\r\n")
	if rest == "" {
		return true
	}
	switch rest[0] {
	case '}', ']':
		return true
	case ',':
		next := strings.TrimLeft(rest[1:], " \t\r\n")
		return next != "" && (next[0] == '"' || next[0] == '{')
	case ':':
		next := strings.TrimLeft(rest[1:], " \t\r\n")
		return next != "" && strings.ContainsRune(`"{[-0123456789tfn`, rune(next[0]))
	}
	return false
}

package handlers

import (
	"errors"
	"log"
	"net/http"
	"strings"

	"project-player/server/i18n"
	"project-player/server/listassistant"
)

// Les échecs de l'assistant dits à une personne (ADR
// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause) : chaque service essayé,
// sa vraie cause, et ce que le fournisseur en a dit. Avant, seul le dernier
// service de la chaîne parlait : Gemini, trop lent, puis Pollinations, qui
// refusait la demande, donnaient « le modèle n'est plus disponible ».

// assistantCause dit en quelques mots, dans la langue lang, pourquoi un
// service n'a rien donné, suivi du code HTTP et du message du fournisseur
// quand il y en a un.
func assistantCause(lang, model string, err error) string {
	var text string
	switch listassistant.Cause(err) {
	case listassistant.CauseNoKey:
		text = i18n.T(lang, "aucune clé enregistrée")
	case listassistant.CauseInvalidKey:
		text = i18n.T(lang, "clé refusée")
	case listassistant.CauseNeedsKey:
		text = i18n.T(lang, "n'accepte plus les demandes sans clé")
	case listassistant.CauseQuota:
		text = i18n.T(lang, "quota atteint")
	case listassistant.CauseModel:
		if model == "" {
			text = i18n.T(lang, "modèle inconnu ou retiré")
		} else {
			text = i18n.T(lang, "modèle « {0} » inconnu ou retiré", model)
		}
	case listassistant.CauseTimeout:
		text = i18n.T(lang, "pas de réponse dans le délai")
	case listassistant.CauseNetwork:
		text = i18n.T(lang, "injoignable depuis le serveur")
	case listassistant.CauseDown:
		text = i18n.T(lang, "en panne ou surchargé")
	case listassistant.CauseRejected:
		text = i18n.T(lang, "demande refusée")
	case listassistant.CauseBadAnswer:
		text = i18n.T(lang, "réponse illisible")
	default:
		text = i18n.T(lang, "échec inattendu")
	}
	if detail := listassistant.Describe(err); detail != "" {
		text += " (" + detail + ")"
	}
	return text
}

// assistantAttempts rend les échecs d'une demande, service par service.
func assistantAttempts(provider listassistant.Provider, err error) []listassistant.Attempt {
	var chain *listassistant.ChainError
	if errors.As(err, &chain) {
		return chain.Attempts
	}
	return []listassistant.Attempt{{Provider: provider, Err: err}}
}

// needsAdmin dit qu'un échec ne passera pas sans un administrateur : une clé
// ou un modèle à revoir.
func needsAdmin(err error) bool {
	switch listassistant.Cause(err) {
	case listassistant.CauseNoKey, listassistant.CauseInvalidKey,
		listassistant.CauseNeedsKey, listassistant.CauseModel:
		return true
	}
	return false
}

// writeListAssistantFailure dit pourquoi l'assistant n'a rien donné. 424 : la
// panne est chez les fournisseurs, et la phrase doit arriver jusqu'à l'app
// (json_errors.go). provider est le dernier service essayé ; le détail de
// chacun part aussi dans le journal (listAssistantChain), sans la clé.
func writeListAssistantFailure(w http.ResponseWriter, provider listassistant.Provider, err error) {
	var quota listassistant.QuotaError
	attempts := assistantAttempts(provider, err)
	switch {
	case len(attempts) == 1 && errors.Is(err, listassistant.ErrNeedsKey):
		writeJSONError(w, statusDependencyFailed,
			"Le service sans clé refuse la demande : un administrateur doit régler un service avec clé.")
		return
	case provider.Keyless() && errors.As(err, &quota) && quota.RetryAfter <= keylessShortWait:
		// Le service espace ses réponses pour tout le serveur : dire combien
		// attendre vaut mieux qu'un « réessayez », et le dire en nombre pour
		// que l'app décompte puis renvoie seule la demande.
		writeAssistantWait(w, quota.RetryAfter)
		return
	case len(attempts) == 1 && provider.Keyless() && errors.Is(err, listassistant.ErrQuota):
		writeJSONError(w, statusDependencyFailed,
			"Le service sans clé a atteint sa limite pour ce serveur. Réessayez plus tard, ou demandez à un administrateur de régler un service avec clé.")
		return
	}
	lang := i18n.FromWriter(w)
	admin, unreadable := false, true
	parts := make([]string, 0, len(attempts))
	for _, a := range attempts {
		admin = admin || needsAdmin(a.Err)
		unreadable = unreadable && errors.Is(a.Err, listassistant.ErrBadAnswer)
		cause := assistantCause(lang, a.Model, a.Err)
		if a.Provider.ID == "" {
			parts = append(parts, cause)
			continue
		}
		parts = append(parts, i18n.T(lang, "{0} : {1}", a.Provider.Label(), cause))
	}
	summary := strings.Join(parts, " ; ")
	switch {
	case unreadable:
		writeJSONError(w, statusDependencyFailed,
			"L'assistant n'a pas su répondre à cette demande ({0}). Reformulez-la.", summary)
	case admin:
		writeJSONError(w, statusDependencyFailed,
			"L'assistant n'a pas pu répondre. {0}. Un administrateur doit revoir ses services dans les réglages.", summary)
	default:
		writeJSONError(w, statusDependencyFailed,
			"L'assistant n'a pas pu répondre. {0}. Réessayez dans un instant.", summary)
	}
}

// logAssistantFailure journalise l'échec d'un service de la chaîne : la
// cause, le code HTTP et le message du fournisseur, jamais la clé.
func logAssistantFailure(c listassistant.Client, err error) {
	log.Printf("list assistant: %s (%s): %v", c.Provider.ID, c.Model, err)
}

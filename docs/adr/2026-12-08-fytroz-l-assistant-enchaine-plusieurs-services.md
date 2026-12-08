# L'assistant enchaîne plusieurs services, classés du meilleur au dernier recours

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-08 (« pouvoir configurer plusieurs IA
  à la fois, chacune avec sa clé, classées en tierlist ; si son quota est atteint, il bascule sur
  la suivante, puis revient à la meilleure quand le quota se libère »). Vérifié par les tests du
  serveur ; pas encore par de vraies demandes aux services.
- **Date :** 2026-12-08
- **Portée :** `server/listassistant/chain.go`, `server/listassistant/provider.go`,
  `server/listassistant/usage.go`, `server/config/list_assistant.go`,
  `server/config/list_assistant_services.go`, `server/database/migrate_list_assistant.go`
  (migration 42), `server/handlers/list_assistant_chain.go`, `server/handlers/list_assistant.go`,
  `server/handlers/recommend_assistant.go`, `server/handlers/settings_list_assistant.go` ; l'écran
  des réglages de l'assistant dans l'app.
- **Amende** l'ADR `2026-12-07-fytroz-l-assistant-repond-sans-cle-par-defaut` (décision 6 : le
  serveur espace désormais lui-même les demandes à Pollinations ; décision 1 : Pollinations n'est
  plus « le » service mais le dernier recours d'un classement) et l'ADR
  `2026-12-07-fytroz-un-assistant-compose-une-liste` (un seul fournisseur réglé ; « changer de
  fournisseur efface la clé du précédent »).

## Contexte

L'assistant n'avait qu'un service à la fois. Les quotas gratuits sont bas et changent sans
prévenir (chez Pollinations, d'après sa documentation : une réponse toutes les 45 secondes et cent
par jour ; les autres publient des limites par minute et par jour propres à chaque modèle) : un soir
chargé, l'assistant répondait « quota atteint » alors qu'un autre service, réglé la veille, aurait
répondu. Changer de service effaçait en plus la clé de l'ancien.

## Décision

1. **Un classement, pas un service.** Les réglages gardent tous les services connus, dans l'ordre
   choisi, chacun avec son interrupteur, sa clé et son modèle (`list_assistant_services`, en
   JSON dans `app_settings`). Une clé ne part jamais chez un autre service, et en régler une
   n'efface plus celle d'un autre. Un service sans clé réglée est sauté.
2. **L'ordre conseillé** (`listassistant.DefaultOrder`) : Groq (gpt-oss-120b), rapide et au quota
   gratuit le plus large ; Google Gemini (2.5 Flash), très bon sur le cinéma mais avec peu de
   demandes gratuites par jour ; OpenRouter (modèle gratuit), dont le modèle change et dont la
   limite du jour est basse ; Pollinations, sans clé, en dernier recours (70 titres au plus, lent à
   reprendre). Un serveur neuf n'a aucune clé : il ne sert donc que Pollinations, comme avant.
3. **Chaque demande repart du haut** (`listassistant.Chain`). Elle va au premier service qui ne se
   repose pas ; s'il échoue, au suivant, et ainsi de suite. Rien ne « rappelle » le meilleur :
   dès que son repos finit, la demande suivante le reprend.
4. **Le repos d'un service** (`listassistant.Health`, en mémoire, effacé au redémarrage) :
   - quota (`429`, ou `402` chez Pollinations) : le délai de `Retry-After` ; sans lui, une minute,
     doublée à chaque refus d'affilée jusqu'à une heure (une limite par minute se libère au premier
     essai, une limite du jour finit au plafond) ;
   - clé refusée ou modèle retiré : 15 minutes, levées par un test réussi ou par une nouvelle clé
     ou un nouveau modèle (l'état est rangé par service, modèle et empreinte de la clé) ;
   - injoignable, ou pas de réponse en 30 secondes : une minute ;
   - réponse illisible : pas de repos, le suivant tente seulement cette demande ;
   - demande abandonnée ou hors délai : ni repos ni relais.
5. **Pollinations est espacé par le serveur.** Après chacune de ses réponses, il se repose
   45 secondes. Contredit la décision 6 de l'ADR `2026-12-07-fytroz-l-assistant-repond-sans-cle-par-defaut`
   parce qu'avec un classement, lui envoyer une demande qu'il refuserait coûte une de ses cent
   réponses du jour et fait attendre la personne, alors qu'un autre service peut répondre tout de
   suite. Sa réponse fait toujours foi au-delà : un `402` avec `Retry-After` allonge le repos.
6. **Quand tous se reposent**, le serveur ne fait partir aucune requête et répond avec le délai du
   premier qui sera libre. La demande ne compte pas dans la limite par personne.
7. **Chaque service compte ses demandes du jour** (`list_assistant_provider_usage`), même refusées
   : c'est ce que son quota compte. Le test d'un service compte aussi, et met à jour son état.
   Chaque réponse compte aussi dans le total de son modèle depuis toujours
   (`list_assistant_model_usage`, migration 43), que l'administrateur lit à côté du service.
8. **L'état en direct** : `GET /api/settings/list-assistant/status` (manage_settings) dit pour
   chaque service, dans l'ordre, s'il répond en ce moment, est prêt, se repose (pourquoi et pour
   combien de secondes), n'a pas de clé ou est éteint, et ses demandes du jour. Elle ne coûte
   aucune demande aux services ; l'app la relit pendant que la page est ouverte.
9. **Migration 42.** Le service, la clé et le modèle d'avant passent dans leur service du
   classement, à sa place dans l'ordre conseillé, puis s'effacent. Le comportement d'un serveur
   migré ne change pas tant qu'aucune autre clé n'est réglée.
10. **Une app d'avant le classement continue de marcher.** `GET /api/settings` rend encore
    `list_assistant_provider`, `…_api_key_set`, `…_hint` et `…_model` pour le premier service prêt ;
    `PUT` avec ces champs règle ce service et le fait passer en tête.

## Conséquences

- Une demande peut attendre plus longtemps quand le premier service tombe (jusqu'à 30 secondes
  avant le relais) ; l'échéance totale reste de 75 secondes.
- L'état des repos se perd au redémarrage : le premier service est alors réessayé, et dit lui-même
  s'il est encore à son quota.
- La clé de chaque service reste un secret : jamais rendue, seulement ses quatre derniers
  caractères.
- Dans l'app, la carte « Assistant IA » de la page Serveur montre le service principal en grand
  et ses relais en file (`settings/widgets/list_assistant_ranking.dart`). L'app envoie toujours le
  classement entier : le serveur range les services dans l'ordre reçu, n'en envoyer qu'un le
  ferait passer en tête. Un service sans clé ou éteint garde sa place dans cet ordre, pour
  retrouver son rang le jour où il est réglé.
- L'état en direct ne se relit que tant que la carte est vue (`OnScreenState`), toutes les huit
  secondes ; un repos se décompte à l'écran entre deux lectures.

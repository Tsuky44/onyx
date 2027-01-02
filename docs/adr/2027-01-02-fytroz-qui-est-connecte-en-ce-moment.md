# Qui est connecté en ce moment

- **Statut :** accepté
- **Date :** 2027-01-02
- **Portée :** `server/presence/`, `server/handlers/presence.go`, `GET /api/admin/activity/live`, `GET /api/admin/visits`, vue d'ensemble d'Activité

## Contexte

La vue d'ensemble disait qui regarde, pas qui est là. `last_seen_at` d'un appareil ne suffit pas : il ne dit ni l'arrivée, ni le départ, ni la durée.

## Décision

- L'app au premier plan tient déjà `GET /api/me/watch-party-invites`. Cette requête tenue vaut présence : aucun nouveau signal, et les apps déjà installées comptent.
- `GET /api/admin/activity/live` porte aussi `online`, et se réveille à une arrivée ou un départ. `session_id` relie une app ouverte à ce qu'elle lit.
- Chaque connexion s'écrit dans `app_visits` (migration 64), lue par `GET /api/admin/visits`. L'app relit ce journal quand la liste des connectés change, jamais en boucle.
- Permission `manage_users`, capacité `presence`. Devant un serveur plus ancien, l'app masque les deux cartes : « on ne sait pas » n'est pas « personne ».
- L'image large d'une lecture vient de la fiche du titre, lue par l'app ; sans elle, l'affiche la remplace.

## Conséquences

- Dans un navigateur, `ApiClient` laisse à la connexion le même délai qu'à la réponse (30 s) : les 10 s d'avant coupaient chaque attente longue, et sortaient la personne des connectés. Un serveur qui ne répond rien du tout s'y constate donc plus tard.
- Une app en arrière-plan n'est pas en ligne.
- Les animations sans fin s'arrêtent en mode léger, et celles d'une lecture quand elle est en pause.

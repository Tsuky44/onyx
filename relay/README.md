# Relais des notifications iPhone

Apple n'accepte que les messages signés par la clé de l'éditeur de l'app. Ce Worker Cloudflare la
détient et remet à Apple ce que les serveurs Onyx lui confient, déjà chiffré pour l'appareil. Android
n'en a pas besoin. Décision : [ADR 2026-12-24](../docs/adr/2026-12-24-tsuky-notifications-web-push-et-relais-iphone.md).

Il tourne à `https://push.tsuky.ovh`, et seulement là : un administrateur n'a rien à installer.

| Route | Rôle |
| --- | --- |
| `POST /v1/subscriptions` | L'app donne son jeton Apple et la clé de son serveur, et reçoit une adresse d'envoi scellée |
| `POST /v1/push/<adresse>` | Un serveur Onyx envoie un message (Web Push, signé par sa clé) |
| `GET /health` | `ok` |

Rien n'est enregistré : l'adresse scellée contient tout ce qu'il faut pour livrer.

## Travailler dessus

```
npm ci
npm run check
npm test
```

## Déployer

```
npx wrangler login
npx wrangler deploy
```

Deux secrets, une seule fois. `wrangler` demande la valeur sans l'afficher :

```
npx wrangler secret put APNS_KEY       # tout le contenu du fichier .p8
npx wrangler secret put SEAL_KEY       # 32 octets au hasard, en base64
```

Changer `SEAL_KEY` périme toutes les adresses : chaque iPhone se réabonne à l'ouverture de l'app.

La clé `.p8` se crée sur <https://developer.apple.com/account/resources/authkeys/list> avec « Apple
Push Notifications service (APNs) ». Elle ne se télécharge qu'une fois et n'entre jamais dans le dépôt.
Ses 10 caractères (`APNS_KEY_ID`)
ne sont pas secrets : ils vont dans `wrangler.jsonc`.

`npx wrangler tail` montre les erreurs en direct. Aucun journal n'est gardé.

# Passage pour la connexion par QR

Un écran à connecter montre un QR, un téléphone déjà connecté lui apporte le serveur et une session.
Quand ils ne peuvent pas se parler sur le réseau local, le téléphone dépose ici un message fermé, et
l'écran le prend. Ce Worker Cloudflare ne peut pas l'ouvrir : la clé est dans le QR. Décision :
[ADR 2026-12-29](../docs/adr/2026-12-29-tsuky-connexion-par-qr-hors-du-reseau-local.md).

Il tourne à `https://link.tsuky.ovh`, et seulement là : un administrateur n'a rien à installer.

| Route | Rôle |
| --- | --- |
| `GET /v1/wait/<secret>` | L'écran attend devant sa boîte (WebSocket). Il répond `ok` à un message reçu, qui s'efface |
| `POST /v1/boxes/<id>` | Le téléphone dépose un message fermé, 8 Ko au plus. `{"waiting": true}` si l'écran écoute |
| `GET /` | Ce que voit quelqu'un qui scanne le QR avec l'appareil photo |
| `GET /health` | `ok` |

`id` est le condensé du secret : lire le QR permet de déposer, pas d'attendre à la place de l'écran.
Un message non pris disparaît au bout de cinq minutes.

## Travailler dessus

```
npm ci
npm run check
npm test
npx wrangler dev --port 8791 --local
```

`test/launcher.test.ts` tient aussi le lanceur LG (`app/webos/`), qui parle au même passage.

Pour essayer l'app contre le passage local : `--dart-define=ONYX_LINK_RELAY=http://localhost:8791`.

## Déployer

```
npx wrangler login
npx wrangler deploy
```

Aucun secret à régler. L'adresse est écrite à trois endroits, qu'un test compare : `wrangler.jsonc`,
`app/lib/services/link_relay/link_box.dart` et `app/webos/link.js`.

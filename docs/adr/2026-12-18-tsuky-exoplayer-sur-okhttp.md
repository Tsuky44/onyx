# ADR — Android : ExoPlayer lit le réseau par un client OkHttp partagé

- **Statut :** accepté, gain non encore mesuré sur appareil
- **Date :** 2026-12-18
- **Portée :** `packages/onyx_player_android` : `build.gradle.kts` (nouvelle dépendance
  `androidx.media3:media3-datasource-okhttp`, qui tire OkHttp 4.12.0), `PlayerHttp.kt` (nouveau),
  `PlayerHost.kt`, `pigeons/messages.dart` (`warmUp`), `test/.../PlayerHttpTest.kt`, et côté app
  `PlaybackSession.warmConnection` et `player_controller_startup.dart`. Complète
  l'[ADR-0009](0009-lecteur-exoplayer-sur-android.md).

## Contexte

1. `DefaultMediaSourceFactory(context, …)` lisait le HTTP avec `DefaultHttpDataSource`, donc
   `HttpURLConnection`. À chaque saut dans le fichier, la source est fermée et la connexion avec
   elle (`disconnect()`).
2. Ouvrir un Matroska en Direct Play fait plusieurs sauts avant la première image : l'en-tête au
   début du fichier, l'index (`Cues`), souvent à la fin, puis le point de reprise. Chacun ouvrait
   une connexion neuve.
3. Le serveur public est derrière un reverse proxy qui négocie HTTP/2 (`h2` en ALPN). Une
   connexion neuve y coûte environ 80 ms depuis le réseau local (TCP 57 ms, TLS 25 ms), et plus
   depuis l'extérieur. Ce coût était payé en série, plusieurs fois, avant l'image.

## Décision

1. **`media3-datasource-okhttp`**, à la version de media3 (une seule version pour tous les
   modules, voir `build.gradle.kts`).
2. **Un seul `OkHttpClient` pour le processus** (`PlayerHttp.client`), partagé par tous les
   lecteurs. Son pool survit à la fin d'une lecture : l'épisode suivant et la session HLS d'un
   changement de qualité retrouvent la connexion ouverte. En HTTP/2, chaque plage est un flux de
   la même connexion, et abandonner une plage n'annule que son flux.
3. **La connexion s'ouvre pendant le ticket.** Le contrôleur connaît le serveur avant le ticket
   de lecture. Il appelle `PlaybackSession.warmConnection`, qu'ExoPlayer traduit en une requête
   `GET /api/ping` jetée, sur le client partagé (`OnyxPlayerApi.warmUp`). La première plage du film
   trouve la connexion, TLS compris, dans le pool. Les autres moteurs n'en font rien. L'appel
   n'est jamais attendu et ne peut pas faire échouer l'ouverture.
4. **Rien d'autre ne change** : mêmes délais que `DefaultHttpDataSource` (8 s), schémas locaux
   (`file://` d'un téléchargement, `content://`) toujours lus par `DefaultDataSource`, mêmes
   extracteurs (`ResyncingExtractorsFactory`).

## Conséquences

- L'APK grossit d'OkHttp et d'Okio (de l'ordre du mégaoctet). Pas de règles R8 à écrire : les
  deux bibliothèques fournissent les leurs.
- Une montée de media3 monte `media3-datasource-okhttp` avec elle, comme les autres modules.
- Sur un serveur local en HTTP/1.1 en clair, le gain est faible : une connexion dont la réponse
  n'a pas été lue jusqu'au bout ne peut pas être réutilisée. Le comportement reste celui d'avant.
- `PlayerHttpTest` épingle le partage du client, les délais, et qu'une adresse non HTTP ne part
  pas.
- Écarté : demander le ticket dès la fiche du média. Un ticket inutilisé reste ouvert côté
  serveur jusqu'à son échéance, et en multi-serveur il doit venir du compte que le lecteur
  épingle. Le préchauffage de la connexion donne l'essentiel du gain sans ces deux risques.

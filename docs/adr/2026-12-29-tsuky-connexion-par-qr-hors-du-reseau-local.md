# La connexion par QR marche hors du réseau local, par un passage aveugle

- **Statut** : Accepté. En ligne sur `link.tsuky.ovh` depuis le 2026-12-29, essayé
  avec le code de l'app ; pas encore essayé sur un téléphone ni un téléviseur.
- **Date** : 2026-12-29
- **Portée** : `link-relay/`, `app/lib/services/link_relay/`, `tv_offer.dart`,
  `tv_login_screen.dart`, `phone_sign_in_panel.dart`,
  `tv_link_scanner_screen.dart`, `app/webos/`, `app/lib/tv/launcher_link.dart`
- **Complète** l'[ADR-0007](0007-appairage-tv-par-lien-local.md),
  l'[ADR-0020](0020-connexion-par-qr-sur-le-web-et-le-desktop.md) et
  l'[ADR-0076](0076-televiseurs-lg-par-l-app-web-en-direct-play.md).

## Contexte

Un écran à connecter montre un QR, et un téléphone lui apporte l'adresse du
serveur et une session (ADR-0007). Il les lui porte par le réseau local. Trois
cas échouaient :

- le téléphone et l'écran ne sont pas sur le même réseau, ou le Wi-Fi isole ses
  clients ;
- l'écran est un téléviseur Samsung : une page web ne peut rien recevoir du
  réseau, il fallait donc saisir l'adresse du serveur ;
- l'écran est un téléviseur LG : son lanceur demandait toujours l'adresse.

Il faut un point que les deux joignent. Un serveur Onyx ne peut pas l'être :
c'est justement lui que l'écran ne connaît pas.

## Décision

Un Worker Cloudflare, `link.tsuky.ovh`, garde un message fermé le temps qu'il
soit pris. Il sert **quand le réseau local ne suffit pas**, sur tous les
appareils.

**Le local d'abord.** Le QR porte les deux voies : `&r=` s'ajoute à l'adresse
locale, et une app plus ancienne l'ignore. Le téléphone essaie l'adresse locale
six secondes, puis propose le passage. L'écran n'ouvre sa connexion au passage
qu'après vingt secondes. Une connexion faite à la maison ne lui coûte rien. Une
page web qui connaît son serveur s'appaire dessus, comme avant.

**Le passage ne peut pas lire.** Le QR contient l'identifiant d'une boîte et une
clé AES-128-GCM, tirées pour cet écran. La clé passe par l'image, jamais par le
réseau : quand le QR est une adresse du passage, elle est derrière le « # ».
L'écran attend avec un secret dont l'identifiant est le condensé : photographier
le QR permet de déposer, pas d'attendre à la place de l'écran. Un message vit
cinq minutes et s'efface dès qu'il est reçu.

**La personne confirme.** Sur le réseau local, l'écran est dans la maison. À
distance, un QR reçu par message ouvrirait le compte chez un inconnu. Le
téléphone nomme donc l'appareil, prévient, et n'ouvre la session qu'après
l'accord. Un refus de l'écran sur le réseau local ne se contourne pas par le
passage.

**L'adresse doit marcher là-bas.** Si le téléphone utilise une adresse privée, il
propose d'indiquer l'adresse publique. L'écran vérifie que le serveur répond
avant de changer quoi que ce soit.

**Une connexion tenue, pas des questions.** L'écran garde une WebSocket que le
Durable Object met en sommeil. Demander toutes les deux secondes coûterait 43 200
requêtes par jour pour un seul écran oublié, sur les 100 000 du forfait gratuit.
Coupée, elle se rouvre de plus en plus tard, jusqu'à cinq minutes.

**LG.** Le lanceur montre lui-même le QR tant qu'il ne connaît pas de serveur,
puis ouvre `<serveur>/#link=…`. L'app web n'adopte cette session que sur un
téléviseur LG et que si aucune n'est ouverte : ailleurs, un lien piégé
connecterait quelqu'un au compte d'un autre. Son QR est écrit en une centaine de
lignes, pour une seule taille, plutôt que d'embarquer une bibliothèque.

## Écarté

- **Workers KV** : une écriture met jusqu'à soixante secondes à se voir ailleurs,
  et mille par jour sont gratuites.
- **Un code court à recopier** : assez court pour se taper, il se devine.
- **Toujours passer par le Worker** : plus simple, mais une connexion à la maison
  dépendrait d'un service extérieur et userait le forfait.

## Conséquences

- L'éditeur exploite un second service. La politique de confidentialité le dit.
- `pointycastle` entre dans l'app : `crypto` ne chiffre pas.
- Le forfait gratuit est partagé avec le relais des notifications. S'il est
  épuisé, le passage répond « indisponible » jusqu'au lendemain et le réseau
  local continue de marcher.
- Le lanceur LG change : il faut réinstaller son `.ipk` pour avoir le QR.
- Le serveur Onyx ne change pas, mais il sert l'app web : la LG n'ouvre la
  session apportée que s'il est à jour. Sinon elle montre l'écran de connexion.

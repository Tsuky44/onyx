# « Ajouter un utilisateur » propose le QR du téléphone

- **Statut :** accepté, demandé par l'utilisateur le 2026-12-06 (« quand on fait ajouter un
  utilisateur faut avoir le QR code »). Vérifié par les tests de l'app et par une capture de l'écran
  en large et en étroit ; **pas encore vu sur un appareil, ni scanné par un vrai téléphone**.
- **Date :** 2026-12-06
- **Portée :** `app/lib/screens/auth/add_user_screen.dart`,
  `app/lib/screens/auth/widgets/phone_sign_in_split.dart` (nouveau),
  `app/lib/screens/auth/phone_sign_in_panel.dart`, `app/lib/screens/auth/login_screen.dart`.
- **Complète** l'ADR-0020 (connexion par QR sur le web et le bureau) et l'ADR-0078 (« Qui
  regarde ? » et l'ajout de quelqu'un).

## Contexte

L'écran de connexion montre un QR à côté du formulaire sur un bureau, une tablette, le web et la
télévision de LG : un téléphone déjà connecté le scanne et ouvre la session sans mot de passe.
« Ajouter un utilisateur », ouvert depuis « Qui regarde ? » ou le menu du compte, ne proposait que
l'identifiant et le mot de passe (et, sur une télévision, un bouton vers l'écran de liaison). Sur un
ordinateur, la personne qu'on ajoute devait donc taper son mot de passe là où l'écran d'à côté
l'en dispensait.

## Décision

1. **Le même panneau, la même mise en page.** `PhoneSignInSplit` porte ce que faisait `_layout` de
   l'écran de connexion : le formulaire seul, ou avec `PhoneSignInPanel`, côte à côte à partir de
   880 de large, le QR sous le formulaire sinon. `PhoneSignInSplit.offeredOn` dit où le QR se
   propose (bureau, tablette, web, télévision sans écoute du réseau). Les deux écrans s'en servent.
2. **`PhoneSignInPanel.onSignedIn`.** L'écran de connexion n'en a pas besoin, l'app le quitte
   d'elle-même. « Ajouter un utilisateur » est posé sur une session ouverte : il se referme quand
   le téléphone a ouvert la sienne, sans rien rendre, comme au retour de l'écran de liaison d'une
   télévision. `addUserAndSwitch` voit déjà que le compte actif a changé.
3. **Sans écoute du réseau** (web, télévision de LG), le code s'ouvre sur le serveur que l'app a
   sous la main. Le QR n'est proposé que si c'est bien celui de l'écran ; sinon le formulaire reste
   seul.
4. Une télévision qui sait écouter le réseau garde son bouton « Se connecter avec son téléphone »
   et son écran de liaison (ADR-0003).

## Conséquences

- En liaison directe, c'est le téléphone qui apporte le serveur et la session : un téléphone
  connecté à un autre serveur ajoute son compte de cet autre serveur, comme le fait déjà l'écran de
  liaison d'une télévision ouvert depuis « Qui regarde ? ».
- Le « ou » entre le formulaire et le QR passe par `tr` (il était écrit en dur).
- Tests : « ajouter quelqu'un ne demande que son identifiant et son mot de passe » (le QR y est) et
  « ajouter quelqu'un par le QR : son téléphone ouvre sa session, l'écran se referme » dans
  `app/test/profile_avatar_test.dart`.

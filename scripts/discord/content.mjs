// Les textes que le bot publie sur le serveur Discord. Ils vivent à part de
// provision.mjs pour se relire et se corriger sans toucher à la mécanique.

const REPO = 'https://github.com/Tsuky44/onyx';
// `tertiary` de design.md : la seule couleur d'accent de la marque.
const ACCENT = 0xadc6ff;

const mention = (id) => `<#${id}>`;
const role = (id) => `<@&${id}>`;
const block = (...lines) => ['```', ...lines, '```'].join('\n');

const SECRETS = '⚠️ Masque l’adresse de ton serveur, tes jetons et tes mots de passe dans les captures et les logs.';
const EN_SECRETS = '⚠️ Redact your server URL, tokens, and passwords in screenshots and logs.';

export function rulesEmbeds(channels, roles) {
  return [
    {
      color: ACCENT,
      title: 'Bienvenue sur Onyx · Welcome to Onyx',
      description: [
        '🇫🇷 **Onyx** est un serveur multimédia auto-hébergé et son application, pensés pour ta bibliothèque personnelle : Direct Play en priorité, un serveur léger, et un lecteur que tu règles comme tu veux. Le projet est en bêta.',
        '',
        '🇬🇧 **Onyx** is a self-hosted media server and app built for your personal library: Direct Play first, a lightweight server, and a customizable player. The project is currently in beta.',
      ].join('\n'),
    },
    {
      color: ACCENT,
      title: '📜 Règlement · Rules',
      description: [
        '🇫🇷',
        '**1. Reste respectueux.** Pas d’insulte, de harcèlement ni de propos discriminatoires. On critique le code, pas les personnes.',
        '**2. Pas de piratage.** Onyx lit ta bibliothèque personnelle. Aucun lien de téléchargement, torrent ou contenu protégé, ni demande d’accès au serveur d’un autre.',
        '**3. Protège tes accès.** Ne publie jamais d’adresse de serveur, jeton, mot de passe ou invitation Onyx. Masque-les dans tes captures et logs.',
        '**4. Poste au bon endroit.** Un sujet par post, et cherche avant d’en ouvrir un nouveau.',
        '**5. Pas de pub ni de spam.** Ni dans les salons, ni en message privé.',
        '**6. Partage du serveur.** Le serveur est ouvert à la communauté et aux bêta-testeurs (https://discord.gg/27e498duuy). Pour la bêta fermée Android ou les tests de MediaHub, demande dans le salon dédié.',
        '**7. L’équipe a le dernier mot.** Les règles Discord s’appliquent aussi ici.',
        '',
        '🇬🇧',
        '**1. Be respectful.** No insults, harassment, or discrimination. Critique code, not people.',
        '**2. No piracy.** Onyx is for your personal library. No download/torrent links, copyrighted content, or asking for access to someone else’s server.',
        '**3. Protect your credentials.** Never share server URLs, tokens, passwords, or Onyx invites. Redact them in screenshots and logs.',
        '**4. Post in the right place.** One topic per post, and search before opening a new one.',
        '**5. No ads or spam.** Neither in channels nor in DMs.',
        '**6. Community server.** The server is open to the community and beta testers (https://discord.gg/27e498duuy). Ask in the dedicated channel to join the Android closed beta or MediaHub testing.',
        '**7. Staff has the final say.** Discord’s Terms and Community Guidelines apply here.',
      ].join('\n'),
    },
    {
      color: ACCENT,
      title: '🧭 Langues et salons · Languages & Channels',
      description: [
        '🇫🇷 Choisis ta langue (`🇫🇷 Français` / `🇬🇧 English`), tes plateformes et tes notifications dans **Salons et rôles** en haut de la liste des salons.',
        `${mention(channels['annonces'])}, ${mention(channels['versions'])} & ${mention(channels['versions-bêta'])} : nouvelles, releases officielles et builds bêta.`,
        `${mention(channels['aide'])}, ${mention(channels['bugs'])}, ${mention(channels['suggestions'])} : entraide, bugs et idées en français.`,
        `${mention(channels['développement'])} : code et architecture.`,
        '',
        '🇬🇧 Pick your language (`🇫🇷 Français` / `🇬🇧 English`), platforms, and notifications in **Channels & Roles** at the top of the channel list.',
        `${mention(channels['annonces'])}, ${mention(channels['versions'])} & ${mention(channels['versions-bêta'])} : announcements, official releases, and beta builds.`,
        `${mention(channels['help'])}, ${mention(channels['bug-reports'])}, ${mention(channels['feature-requests'])} : English support, bugs, and ideas.`,
        `${mention(channels['développement'])} : code and architecture.`,
      ].join('\n'),
    },
    {
      color: ACCENT,
      title: '🛡️ L’équipe et les rôles · Team & Roles',
      description: [
        `${role(roles['Créateur'])} : auteur d’Onyx / creator of Onyx.`,
        `${role(roles['Administrateur'])} : gère le serveur, ses salons et ses rôles / server admin.`,
        `${role(roles['Modérateur'])} : fait respecter le règlement / enforces the rules.`,
        `${role(roles['Assistant'])} : range les salons et aide à la modération / helps tidy channels.`,
        '',
        `${role(roles['Contributeur'])}, ${role(roles['Membre fondateur'])} & ${role(roles['Bêta-testeur'])} : attribués par l’équipe / granted by staff.`,
      ].join('\n'),
    },
  ];
}

export function announcement(channels) {
  return {
    color: ACCENT,
    title: '🎬 Le Discord d’Onyx est ouvert · Welcome to the Onyx Discord',
    description: [
      '🇫🇷 C’est ici que tu trouveras les annonces du projet.',
      `Commence par ${mention(channels['règlement'])}, choisis ta langue dans **Salons et rôles**, puis passe dire bonjour dans ${mention(channels['général'])}.`,
      'Onyx est en bêta et tout y est gratuit aujourd’hui. Si tu installes un serveur pendant la bêta, tu gardes Onyx Premium à vie : c’est l’offre fondateur.',
      '',
      '🇬🇧 This is where project announcements are posted.',
      `Start with ${mention(channels['règlement'])}, pick your language in **Channels & Roles**, then say hi in ${mention(channels['general'])}.`,
      'Onyx is currently in beta and completely free. Set up a server during the beta and keep Onyx Premium for life with the Founder offer.',
    ].join('\n'),
  };
}

export function contributing() {
  return {
    color: ACCENT,
    title: '🔧 Contribuer à Onyx · Contributing to Onyx',
    description: [
      `🇫🇷 Le code est sur [GitHub](${REPO}) : serveur Go et app Flutter (source disponible, licence PolyForm Noncommercial).`,
      `• Ouvre d’abord une [issue](${REPO}/issues) avant une PR conséquente, un sujet par PR, CI verte, et accepte le [CLA](${REPO}/blob/master/CLA.md). Détails dans [CONTRIBUTING.md](${REPO}/blob/master/CONTRIBUTING.md).`,
      '',
      `🇬🇧 The code is on [GitHub](${REPO}): Go server & Flutter app (source-available, PolyForm Noncommercial license).`,
      `• Open an [issue](${REPO}/issues) first for non-trivial changes, one topic per PR, passing CI, and accept the [CLA](${REPO}/blob/master/CLA.md). Details in [CONTRIBUTING.md](${REPO}/blob/master/CONTRIBUTING.md).`,
    ].join('\n'),
  };
}

// Le mode d'emploi épinglé en tête de chaque forum : quoi mettre dans un post,
// avec un modèle à copier.
export function forumGuides(channels) {
  return {
    aide: {
      title: '📌 À lire avant de demander de l’aide',
      embeds: [{
        color: ACCENT,
        title: '🆘 Comment demander de l’aide',
        description: [
          '**Avant de poster**',
          '• Cherche si la question a déjà une réponse dans ce forum.',
          '• Vérifie que ton serveur et ton application sont à jour.',
          '',
          '**Dans ton post**',
          '• Un titre qui décrit le souci : « Pas de son sur Apple TV avec un fichier DTS » plutôt que « Ça marche pas ».',
          '• L’étiquette de ta plateforme.',
          '• Une seule question par post.',
          '',
          '**Modèle à copier**',
          block(
            'Plateforme et version de l’app :',
            'Version du serveur et installation (Docker, NAS, autre) :',
            'Ce que je veux faire :',
            'Ce qui se passe :',
            'Ce que j’ai déjà essayé :',
          ),
          'La version de l’app se trouve dans Réglages → À propos.',
          '',
          SECRETS,
          '',
          'Quand c’est réglé, dis-le dans le post : l’équipe y mettra l’étiquette **Résolu**.',
        ].join('\n'),
      }],
    },
    bugs: {
      title: '📌 À lire avant de signaler un bug',
      embeds: [{
        color: ACCENT,
        title: '🐛 Comment signaler un bug',
        description: [
          '**Avant de poster**',
          '• Cherche si le bug est déjà signalé : ajoute ton cas dans le post existant plutôt que d’en ouvrir un autre.',
          `• Si tu n’es pas sûr que ce soit un bug, passe d’abord par ${mention(channels['aide'])}.`,
          '',
          '**Dans ton post**',
          '• Un bug par post, avec un titre précis.',
          '• L’étiquette de la plateforme touchée.',
          '• Une capture ou une courte vidéo si le problème se voit.',
          '',
          '**Modèle à copier**',
          block(
            'Plateforme et version de l’app :',
            'Version du serveur et installation (Docker, NAS, autre) :',
            'Étapes pour reproduire :',
            '1.',
            '2.',
            'Ce que j’attendais :',
            'Ce qui s’est passé :',
            'Fréquence : toujours / parfois / une seule fois',
            'Pour un souci de lecture, conteneur et codecs du fichier :',
          ),
          SECRETS,
          '',
          '**Ensuite**',
          '🔎 **Confirmé** : l’équipe a reproduit le bug et travaille dessus.',
          '❓ **Besoin d’infos** : il manque de quoi le reproduire.',
          '✅ **Corrigé** : le correctif est dans une version publiée.',
        ].join('\n'),
      }],
    },
    suggestions: {
      title: '📌 À lire avant de proposer une idée',
      embeds: [{
        color: ACCENT,
        title: '💡 Comment proposer une idée',
        description: [
          '**Avant de poster**',
          '• Cherche si l’idée existe déjà : un 👍 sur le post d’origine compte plus qu’un doublon.',
          '',
          '**Dans ton post**',
          '• Une idée par post, avec un titre qui la résume : « Choisir la piste audio par défaut par série ».',
          '• Commence par le besoin, pas par la solution : ce que tu veux faire et pourquoi tu n’y arrives pas aujourd’hui.',
          '• L’étiquette de la partie concernée : Lecteur, Médiathèque, Serveur, Interface ou Hors ligne.',
          '',
          '**Modèle à copier**',
          block(
            'Le besoin :',
            'Ce que je fais aujourd’hui à la place :',
            'Ce que je propose :',
            'Plateformes concernées :',
          ),
          '**Ensuite**',
          'Les votes 👍 aident à choisir, mais ne décident pas seuls : Onyx doit rester léger.',
          '🗓️ **Prévu** : l’idée est retenue.',
          '✅ **Fait** : elle est dans une version publiée.',
          '🚫 **Écarté** : elle ne sera pas faite, avec la raison dans le post.',
        ].join('\n'),
      }],
    },
    help: {
      tag: 'Read first',
      title: '📌 Read before asking for help',
      embeds: [{
        color: ACCENT,
        title: '🆘 How to ask for help',
        description: [
          '**Before posting**',
          '• Search if your question was already answered here.',
          '• Make sure both your server and app are up to date.',
          '',
          '**In your post**',
          '• Use a clear title: "No audio on Apple TV with DTS file" rather than "It does not work".',
          '• Pick your platform tag.',
          '• One question per post.',
          '',
          '**Template to copy**',
          block(
            'Platform and app version:',
            'Server version and setup (Docker, NAS, other):',
            'What I want to do:',
            'What happens instead:',
            'What I already tried:',
          ),
          'You can find the app version in Settings → About.',
          '',
          EN_SECRETS,
          '',
          'Once resolved, let us know in the thread so staff can mark it **Solved**.',
        ].join('\n'),
      }],
    },
    'bug-reports': {
      tag: 'Read first',
      title: '📌 Read before reporting a bug',
      embeds: [{
        color: ACCENT,
        title: '🐛 How to report a bug',
        description: [
          '**Before posting**',
          '• Search if the bug is already reported: add your details to the existing post instead of duplicating.',
          `• If you are unsure whether it is a bug, ask in ${mention(channels['help'])} first.`,
          '',
          '**In your post**',
          '• One bug per post, with a specific title.',
          '• Pick the affected platform tag.',
          '• Attach a screenshot or short clip if the issue is visual.',
          '',
          '**Template to copy**',
          block(
            'Platform and app version:',
            'Server version and setup (Docker, NAS, other):',
            'Steps to reproduce:',
            '1.',
            '2.',
            'Expected behavior:',
            'Actual behavior:',
            'Frequency: always / sometimes / once',
            'For playback issues, file container & codecs:',
          ),
          EN_SECRETS,
          '',
          '**Next steps**',
          '🔎 **Confirmed**: staff reproduced the bug and is working on it.',
          '❓ **Need info**: more details are needed to reproduce.',
          '✅ **Fixed**: the fix is in a published release.',
        ].join('\n'),
      }],
    },
    'feature-requests': {
      tag: 'Read first',
      title: '📌 Read before suggesting an idea',
      embeds: [{
        color: ACCENT,
        title: '💡 How to suggest an idea',
        description: [
          '**Before posting**',
          '• Search if the idea already exists: a 👍 on the original post counts more than a duplicate.',
          '',
          '**In your post**',
          '• One idea per post, with a clear title: "Per-series default audio track".',
          '• Start with the problem, not the solution: what you want to achieve and why you cannot today.',
          '• Pick the relevant tag: Player, Library, Server, UI, or Offline.',
          '',
          '**Template to copy**',
          block(
            'The problem / need:',
            'What I do today instead:',
            'What I suggest:',
            'Affected platforms:',
          ),
          '**Next steps**',
          '👍 votes help prioritize, though Onyx stays intentionally lightweight.',
          '🗓️ **Planned**: accepted for a future release.',
          '✅ **Done**: shipped in a published release.',
          '🚫 **Declined**: will not be implemented, with the reason in the thread.',
        ].join('\n'),
      }],
    },
  };
}

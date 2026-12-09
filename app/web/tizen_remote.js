/*
  La télécommande Samsung (Tizen), rendue lisible par Flutter.

  Sur Tizen, deux particularités empêchent une app Flutter Web de réagir à la
  télécommande telle quelle :
  1. Les touches multimédias (Lecture, Pause, Avance rapide…) ne sont pas
     livrées à la page tant qu'elles n'ont pas été déclarées via
     `tizen.tvinputdevice.registerKey(...)`.
  2. La touche Retour arrive avec le `keyCode` 10009 (et non Escape), et
     Lecture/Pause avec 10252 — leur `key` vaut souvent « Unidentified ».

  Chargé avant flutter_bootstrap.js, sans async ni defer : Flutter écoute la
  fenêtre en phase de capture dès le démarrage, et une réécriture posée avant
  lui garantit qu'il ne voit chaque touche qu'une seule fois.

  L'appui long sur Retour (10009, `event.repeat === true`) est réservé par
  Samsung pour forcer la fermeture de l'app : on ne l'intercepte jamais.
*/
(function () {
  if (!/\btizen\b/i.test(navigator.userAgent)) return;

  // Déclaration obligatoire des touches médias auprès du système Tizen.
  // Chaque touche est enregistrée dans son propre try/catch : un modèle qui
  // n'a pas une touche ne doit pas bloquer l'enregistrement des suivantes.
  var REGISTER_KEYS = [
    'MediaPlay',
    'MediaPause',
    'MediaPlayPause',
    'MediaStop',
    'MediaFastForward',
    'MediaRewind',
    'MediaTrackPrevious',
    'MediaTrackNext',
    'Info'
  ];

  try {
    var tvInput = window.tizen && window.tizen.tvinputdevice;
    if (tvInput && typeof tvInput.registerKey === 'function') {
      for (var i = 0; i < REGISTER_KEYS.length; i++) {
        try {
          tvInput.registerKey(REGISTER_KEYS[i]);
        } catch (e) {
          // Touche absente sur ce modèle de télécommande.
        }
      }
    }
  } catch (e) {
    // Hors environnement Tizen complet (ex. prévisualisation navigateur).
  }

  var NAMES = {
    // Retour Samsung → Escape, que tout l'habillage TV traite comme un retour.
    10009: 'Escape',
    415: 'MediaPlay',
    19: 'MediaPause',
    10252: 'MediaPlayPause',
    413: 'MediaStop',
    417: 'MediaFastForward',
    412: 'MediaRewind',
    10232: 'MediaTrackPrevious',
    10233: 'MediaTrackNext'
  };

  var rewriting = false;

  function rewrite(event) {
    if (rewriting) return;
    var code = event.keyCode;
    // L'appui long sur Retour est réservé au système Tizen (fermeture forcée).
    if (code === 10009 && event.repeat) return;

    var name = NAMES[code];
    if (!name || name === event.key || !event.target) return;

    event.preventDefault();
    event.stopImmediatePropagation();
    rewriting = true;
    try {
      event.target.dispatchEvent(new KeyboardEvent(event.type, {
        key: name,
        code: name,
        keyCode: code,
        repeat: event.repeat,
        bubbles: true,
        cancelable: true,
        composed: true
      }));
    } finally {
      rewriting = false;
    }
  }

  window.addEventListener('keydown', rewrite, true);
  window.addEventListener('keyup', rewrite, true);
})();

/*
  La saisie de texte sur un téléviseur Samsung (Tizen).

  Flutter Web écrit dans un champ HTML invisible, sur lequel le clavier virtuel
  de Samsung ne s'ouvre pas. OK sur un champ de l'app ouvre donc ici un vrai
  champ, visible, comme le décrit Samsung : le clavier s'affiche quand il prend
  le focus (et sur OK s'il est resté fermé), « Terminé » envoie 65376,
  « Annuler » 65385.

  Tant que la saisie est ouverte, la page de Flutter est masquée : un élément
  masqué ne peut pas prendre le focus, et Flutter, qui le reprend à sa guise,
  referme sinon le clavier à peine ouvert.

  Chargé avant `tizen_remote.js` et Flutter : tant que le champ est ouvert, les
  touches sont pour lui seul, et le premier écouteur posé sur la fenêtre est le
  seul qui puisse les leur cacher.
*/
(function () {
  if (!/\btizen\b/i.test(navigator.userAgent)) return;

  var IME_DONE = 65376;
  var IME_CANCEL = 65385;
  var BACK = 10009;
  var ESCAPE = 27;
  var OK = 13;
  // Le temps de relâcher OK, et au clavier précédent de se ranger : sans quoi
  // la même pression arrive au clavier qui s'ouvre.
  var FOCUS_DELAY_MS = 400;

  // La saisie ouverte, ou null.
  var current = null;

  function finish(submitted) {
    var entry = current;
    if (!entry) return;
    current = null;
    clearTimeout(entry.focusTimer);
    var value = entry.field.value;
    entry.field.blur();
    entry.backdrop.parentNode.removeChild(entry.backdrop);
    showApp(true);
    var previous = entry.previous;
    if (previous && previous !== document.body && previous.focus) {
      previous.focus({ preventScroll: true });
    }
    // Après la touche en cours : la suite peut ouvrir le champ suivant.
    setTimeout(function () {
      entry.onClose(value, submitted);
    }, 0);
  }

  function showApp(visible) {
    var views = document.querySelectorAll('flutter-view, flt-glass-pane');
    for (var i = 0; i < views.length; i++) {
      views[i].style.visibility = visible ? '' : 'hidden';
    }
  }

  function onKey(event) {
    if (!current) return;
    event.stopImmediatePropagation();
    if (event.type !== 'keydown') return;
    // Jamais de preventDefault sur les autres touches : le champ en a besoin.
    var code = event.keyCode;
    if (code === IME_DONE) {
      event.preventDefault();
      finish(true);
    } else if (code === IME_CANCEL || code === BACK || code === ESCAPE) {
      event.preventDefault();
      finish(false);
    } else if (code === OK && document.activeElement !== current.field) {
      current.field.focus();
    }
  }

  window.addEventListener('keydown', onKey, true);
  window.addEventListener('keyup', onKey, true);

  // `type` est celui d'un <input>, `multiline` donne un <textarea>.
  window.onyxTizenKeyboard = function (value, type, label, multiline, onClose) {
    finish(false);

    var backdrop = document.createElement('div');
    backdrop.style.cssText =
      'position:fixed;left:0;top:0;right:0;bottom:0;z-index:2147483647;' +
      'background:#0d0d0f';

    // En haut : le clavier de Samsung occupe le bas de l'écran.
    var panel = document.createElement('div');
    panel.style.cssText =
      'position:absolute;left:20%;right:20%;top:12%;' +
      'font-family:sans-serif;color:#fff';

    var title = document.createElement('div');
    title.textContent = label;
    title.style.cssText = 'font-size:1.8vw;margin-bottom:1vw';

    var field = document.createElement(multiline ? 'textarea' : 'input');
    if (!multiline) field.type = type;
    field.value = value;
    field.setAttribute('autocomplete', 'off');
    field.setAttribute('autocorrect', 'off');
    field.setAttribute('autocapitalize', 'off');
    field.spellcheck = false;
    field.style.cssText =
      'box-sizing:border-box;width:100%;font-size:2.2vw;padding:1vw;' +
      'border:0.2vw solid #fff;border-radius:0.6vw;outline:none;' +
      'background:#1b1b1f;color:#fff';

    panel.appendChild(title);
    panel.appendChild(field);
    backdrop.appendChild(panel);

    current = {
      backdrop: backdrop,
      field: field,
      previous: document.activeElement,
      onClose: onClose
    };
    document.body.appendChild(backdrop);
    showApp(false);
    current.focusTimer = setTimeout(function () {
      field.focus();
    }, FOCUS_DELAY_MS);
  };
})();

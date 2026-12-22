/*
  La console, muette sur un téléviseur Samsung (Tizen).

  Du texte technique s'affichait par moments par-dessus l'app sur un téléviseur
  de 2024. Onyx ne dessine aucun journal à l'écran : ce qu'il écrit ne sort que
  par la console du navigateur, et une erreur que personne ne rattrape y va
  aussi. Rien n'est perdu : `ClientLog` garde les mêmes lignes, lisibles dans
  Paramètres → Journal.

  Pour déboguer avec l'inspecteur : `localStorage.setItem('onyx_console', '1')`,
  puis relancer l'app.

  Chargé en premier, avant `webapis.js` et Flutter, qui écrivent eux aussi.
*/
(function () {
  if (!/\btizen\b/i.test(navigator.userAgent)) return;
  try {
    if (window.localStorage.getItem('onyx_console') === '1') return;
  } catch (e) {
    // Stockage refusé : la console reste muette.
  }

  function silent() {}
  ['log', 'info', 'warn', 'error', 'debug', 'trace'].forEach(function (name) {
    window.console[name] = silent;
  });

  // Le moteur web n'écrit pas dans la console une erreur déjà traitée.
  function handled(event) {
    event.preventDefault();
  }
  window.addEventListener('error', handled);
  window.addEventListener('unhandledrejection', handled);
})();

// Le lanceur LG attend un téléphone au passage (`link-relay/`).
//
// Une page ne peut rien recevoir du réseau local, et sans serveur connu il n'y
// a personne d'autre à qui demander. C'est le même échange que dans l'app
// (`app/lib/services/link_relay/`), en ES5 : le QR porte l'adresse d'une boîte
// et sa clé, le téléphone y dépose le serveur et une session, fermés.
(function (root) {
  // La même adresse que `LinkRelay.origin` dans l'app.
  var ORIGIN = 'https://link.tsuky.ovh';
  var FIRST_RETRY_MS = 3000, LONGEST_RETRY_MS = 300000, HEARTBEAT_MS = 45000;
  var NONCE = 12;

  function encode(bytes) {
    return btoa(String.fromCharCode.apply(null, bytes))
      .replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
  }
  function utf8(text) { return new TextEncoder().encode(text); }

  // Un téléviseur sans ce qu'il faut garde la saisie de l'adresse.
  function supported() {
    return !!(root.crypto && root.crypto.subtle && root.WebSocket && root.TextEncoder);
  }

  // Ouvre une boîte. [ready] reçoit l'adresse à mettre dans le QR, [received]
  // le message du téléphone. Rend de quoi arrêter.
  function wait(name, ready, received) {
    var stopped = false, socket = null, timer = 0, beat = 0, failures = 0;
    var subtle = root.crypto.subtle;
    var secret = encode(root.crypto.getRandomValues(new Uint8Array(16)));
    var rawKey = root.crypto.getRandomValues(new Uint8Array(16));
    var id = '', key = null;

    function read(sealed) {
      return subtle.decrypt(
        { name: 'AES-GCM', iv: sealed.slice(0, NONCE), additionalData: utf8(id) },
        key, sealed.slice(NONCE)
      ).then(function (plain) {
        return JSON.parse(new TextDecoder().decode(plain));
      });
    }

    function listen() {
      if (stopped) return;
      var opened = Date.now();
      var current = socket = new WebSocket(ORIGIN.replace(/^http/, 'ws') + '/v1/wait/' + secret);
      current.binaryType = 'arraybuffer';
      current.onopen = function () {
        beat = setInterval(function () { current.send('ping'); }, HEARTBEAT_MS);
      };
      current.onmessage = function (event) {
        if (!(event.data instanceof ArrayBuffer)) return;
        // Lisible ou non : un message illisible occuperait la boîte.
        current.send('ok');
        read(event.data).then(function (letter) {
          if (stopped) return;
          stop();
          received(letter);
        }, function () {
          // Déposé par quelqu'un qui n'a pas vu l'écran : on attend toujours.
        });
      };
      current.onclose = function () {
        clearInterval(beat);
        if (stopped) return;
        if (Date.now() - opened > 60000) failures = 0;
        timer = setTimeout(listen, Math.min(FIRST_RETRY_MS * Math.pow(2, failures++), LONGEST_RETRY_MS));
      };
    }

    function stop() {
      stopped = true;
      clearTimeout(timer);
      clearInterval(beat);
      if (socket) socket.close();
    }

    Promise.all([
      subtle.digest('SHA-256', utf8(secret)),
      subtle.importKey('raw', rawKey, 'AES-GCM', false, ['decrypt'])
    ]).then(function (parts) {
      if (stopped) return;
      var idBytes = new Uint8Array(parts[0]).subarray(0, 16);
      id = encode(idBytes);
      key = parts[1];
      var box = new Uint8Array(32);
      box.set(idBytes);
      box.set(rawKey, 16);
      ready(ORIGIN + '/#r=' + encode(box) + '&n=' + encodeURIComponent(name));
      listen();
    }, function () {
      // Pas de chiffrement sur ce téléviseur : l'adresse se saisit.
    });
    return stop;
  }

  // Le fragment qui remet la session à l'app web : il ne part pas au serveur.
  function fragment(letter) {
    return '#link=' + encode(utf8(JSON.stringify({ token: letter.token, user: letter.user })));
  }

  root.onyxLink = { supported: supported, wait: wait, fragment: fragment };
})(this);

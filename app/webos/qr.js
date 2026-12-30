// Le QR du lanceur LG : une adresse de 84 octets au plus, en version 5, niveau M.
//
// Une seule taille, donc aucune table : `link-relay/test/launcher.test.ts`
// compare le résultat à celui du paquet `qr` de l'app. ES5, comme index.html.
(function (root) {
  var SIZE = 37;
  var CAPACITY = 84;
  // Version 5-M : deux blocs de 43 octets, 24 octets de correction chacun.
  var BLOCK_DATA = 43, BLOCK_ECC = 24;
  // Niveau M, masque 0 : 15 bits déjà protégés et masqués par la norme.
  var FORMAT = 0x5412;

  function multiply(a, b) {
    var product = 0;
    for (; b; b >>= 1) {
      if (b & 1) product ^= a;
      a <<= 1;
      if (a & 256) a ^= 0x11d;
    }
    return product;
  }

  function correction(data) {
    var generator = [1], power = 1, i, j;
    for (i = 0; i < BLOCK_ECC; i++) {
      var next = generator.concat(0);
      for (j = 0; j < generator.length; j++) next[j + 1] ^= multiply(generator[j], power);
      generator = next;
      power = multiply(power, 2);
    }
    var rest = data.slice();
    for (i = 0; i < BLOCK_ECC; i++) rest.push(0);
    for (i = 0; i < data.length; i++) {
      var factor = rest[i];
      for (j = 0; j < generator.length; j++) rest[i + j] ^= multiply(generator[j], factor);
    }
    return rest.slice(data.length);
  }

  function codewords(text) {
    var bits = [], bytes = [], i, j;
    function push(value, count) {
      for (var bit = count - 1; bit >= 0; bit--) bits.push((value >> bit) & 1);
    }
    push(4, 4); // des octets
    push(text.length, 8);
    for (i = 0; i < text.length; i++) push(text.charCodeAt(i), 8);
    push(0, 4);
    while (bits.length % 8) bits.push(0);
    for (i = 0; i < bits.length; i += 8) {
      var value = 0;
      for (j = 0; j < 8; j++) value = value * 2 + bits[i + j];
      bytes.push(value);
    }
    for (i = 0; bytes.length < 2 * BLOCK_DATA; i++) bytes.push(i % 2 ? 0x11 : 0xec);

    var first = bytes.slice(0, BLOCK_DATA), second = bytes.slice(BLOCK_DATA);
    var out = [];
    for (i = 0; i < BLOCK_DATA; i++) out.push(first[i], second[i]);
    first = correction(first);
    second = correction(second);
    for (i = 0; i < BLOCK_ECC; i++) out.push(first[i], second[i]);
    return out;
  }

  // Les lignes du QR, vrai pour un carré noir. Null si [text] n'y tient pas.
  root.onyxQr = function (text) {
    if (text.length > CAPACITY || /[^\x20-\x7e]/.test(text)) return null;
    var grid = [], row, column, i;
    for (row = 0; row < SIZE; row++) grid.push([]);

    function square(centerRow, centerColumn, radius, dark) {
      for (var r = -radius; r <= radius; r++) {
        for (var c = -radius; c <= radius; c++) {
          var y = centerRow + r, x = centerColumn + c;
          if (y < 0 || x < 0 || y >= SIZE || x >= SIZE) continue;
          grid[y][x] = dark(Math.max(Math.abs(r), Math.abs(c)));
        }
      }
    }
    function finder(distance) { return distance !== 2 && distance !== 4; }
    square(3, 3, 4, finder);
    square(3, SIZE - 4, 4, finder);
    square(SIZE - 4, 3, 4, finder);
    square(30, 30, 2, function (distance) { return distance !== 1; });
    for (i = 8; i < SIZE - 8; i++) grid[6][i] = grid[i][6] = i % 2 === 0;

    for (i = 0; i < 15; i++) {
      var bit = ((FORMAT >> i) & 1) === 1;
      grid[i < 6 ? i : i < 8 ? i + 1 : SIZE - 15 + i][8] = bit;
      grid[8][i < 8 ? SIZE - 1 - i : i < 9 ? 7 : 14 - i] = bit;
    }
    grid[SIZE - 8][8] = true;

    var words = codewords(text), index = 0, up = true;
    for (column = SIZE - 1; column > 0; column -= 2) {
      if (column === 6) column--;
      for (i = 0; i < SIZE; i++) {
        row = up ? SIZE - 1 - i : i;
        for (var side = 0; side < 2; side++) {
          var at = column - side;
          if (grid[row][at] !== undefined) continue;
          var word = words[index >> 3];
          var dark = word !== undefined && ((word >> (7 - (index & 7))) & 1) === 1;
          grid[row][at] = (row + at) % 2 === 0 ? !dark : dark;
          index++;
        }
      }
      up = !up;
    }
    return grid;
  };
})(this);

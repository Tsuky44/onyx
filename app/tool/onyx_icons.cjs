// Fabrique `assets/fonts/OnyxIcons.ttf` : les icônes que Phosphor n'a pas,
// dessinées au même trait (16 sur 256, bouts ronds) et posées dans le même
// gabarit (em 1024, ascendante 960), pour qu'elles s'alignent sur les siennes.
//
// À lancer après avoir changé un dessin, dans un dossier où `svg2ttf` est
// installé (`npm i svg2ttf@6.0.3`) ; l'app, elle, n'a pas besoin de Node :
//
//   node tool/onyx_icons.cjs assets/fonts/OnyxIcons.ttf
//
// Un glyphe de plus prend le point de code suivant, et son nom dans
// `lib/theme/app_icons.dart`.
'use strict';
const fs = require('fs');
const { createRequire } = require('module');
const svg2ttf = createRequire(process.cwd() + '/')('svg2ttf');

const HALF = 8; // la moitié du trait
const ROUND = 1 - 0.5522848; // un quart de cercle en courbe de Bézier

/** Un rectangle arrondi plein ; `hole` le parcourt à l'envers et l'évide. */
function rounded(x0, y0, x1, y1, r, hole = false) {
  const k = r * ROUND;
  const corners = [
    [[x1 - r, y0], [x1 - k, y0], [x1, y0 + k], [x1, y0 + r]],
    [[x1, y1 - r], [x1, y1 - k], [x1 - k, y1], [x1 - r, y1]],
    [[x0 + r, y1], [x0 + k, y1], [x0, y1 - k], [x0, y1 - r]],
    [[x0, y0 + r], [x0, y0 + k], [x0 + k, y0], [x0 + r, y0]],
  ];
  return hole ? corners.reverse().map((c) => [...c].reverse()) : corners;
}

const outline = (x0, y0, x1, y1, r) => [
  rounded(x0 - HALF, y0 - HALF, x1 + HALF, y1 + HALF, r + HALF),
  rounded(x0 + HALF, y0 + HALF, x1 - HALF, y1 - HALF, r - HALF, true),
];
const disc = (x, y, r) => [rounded(x - r, y - r, x + r, y + r, r)];
/** Un trait horizontal à bouts ronds. */
const bar = (x0, x1, y) =>
  [rounded(x0 - HALF, y - HALF, x1 + HALF, y + HALF, HALF)];

/** Un arc de cercle au trait, à bouts ronds, de [a0] à [a1] (en tours de π). */
function arc(cx, cy, r, a0, a1) {
  const [from, to] = [a0 * Math.PI, a1 * Math.PI];
  // Un point à la distance [d] du centre sous l'angle [a], décalé de [t] le
  // long de la tangente.
  const at = (a, d, t = 0) => [
    cx + d * Math.cos(a) - t * Math.sin(a),
    cy + d * Math.sin(a) + t * Math.cos(a),
  ];
  const [outer, inner] = [r + HALF, r - HALF];
  const h = (4 / 3) * Math.tan((to - from) / 4);
  const k = HALF * (1 - ROUND);
  return [[
    [at(from, outer), at(from, outer, h * outer), at(to, outer, -h * outer), at(to, outer)],
    [at(to, outer), at(to, outer, k), at(to, r + k, HALF), at(to, r, HALF)],
    [at(to, r, HALF), at(to, r - k, HALF), at(to, inner, k), at(to, inner)],
    [at(to, inner), at(to, inner, -h * inner), at(from, inner, h * inner), at(from, inner)],
    [at(from, inner), at(from, inner, -k), at(from, r - k, -HALF), at(from, r, -HALF)],
    [at(from, r, -HALF), at(from, r + k, -HALF), at(from, outer, -k), at(from, outer)],
  ]];
}

/** Les contours dans le repère de la police (y en haut). */
function toPath(contours) {
  const point = ([x, y]) => `${(x * 4).toFixed(1)} ${(960 - y * 4).toFixed(1)}`;
  return contours
    .map((corners) => corners
      .map(([from, c1, c2, to], i) =>
        `${i === 0 ? 'M' : 'L'}${point(from)}C${point(c1)} ${point(c2)} ${point(to)}`)
      .join('') + 'Z')
    .join('');
}

const glyphs = {
  // Une télécommande qui émet : sans ses ondes, droite, elle se confondait avec
  // un téléphone.
  remote: {
    code: 0xe900,
    path: toPath([
      ...outline(88, 104, 168, 240, 24),
      ...disc(128, 148, 14),
      ...bar(116, 140, 192),
      ...arc(128, 92, 34, -0.8, -0.2),
      ...arc(128, 92, 68, -0.78, -0.22),
    ]),
  },
};

const svg = `<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"><defs>
<font id="OnyxIcons" horiz-adv-x="1024">
<font-face font-family="OnyxIcons" units-per-em="1024" ascent="960" descent="-64"/>
<missing-glyph horiz-adv-x="1024"/>
${Object.entries(glyphs).map(([name, { code, path }]) =>
    `<glyph glyph-name="${name}" unicode="&#x${code.toString(16)};" horiz-adv-x="1024" d="${path}"/>`).join('\n')}
</font></defs></svg>`;

// Une date fixe : le même dessin rend le même fichier.
fs.writeFileSync(process.argv[2], Buffer.from(svg2ttf(svg, { ts: 1798416000 }).buffer));

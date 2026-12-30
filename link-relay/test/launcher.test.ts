// Le lanceur LG (`app/webos/`) parle au même passage que l'app, dans un autre
// langage : ces tests tiennent les deux ensemble.

import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { runInNewContext } from "node:vm";

import { boxId } from "../src/router.ts";

const read = (path: string): string => readFileSync(new URL(`../../${path}`, import.meta.url), "utf8");

/** Le script tel que la page le charge, avec ce qu'un téléviseur lui donne. */
function load(path: string, page: Record<string, unknown> = {}): any {
  runInNewContext(read(path), Object.assign(page, { window: page }));
  return page;
}

// Produit par le paquet Dart `qr`, version 5, niveau M, masque 0.
const URL_IN_QR = "https://link.tsuky.ovh/#r=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&n=TV%20LG";
const QR = `
#######..##..#..#..##.##..#...#######
#.....#.#..#.#.#..##...#.###..#.....#
#.###.#.....##....###.#.#...#.#.###.#
#.###.#..#..####.###....#.#.#.#.###.#
#.###.#.##......#.#..#.#..##..#.###.#
#.....#....####.##.###.##.###.#.....#
#######.#.#.#.#.#.#.#.#.#.#.#.#######
.........#...#..##.#.#...##..........
#.#.#.#..#...####....##.#.......#..#.
...#....#..#.#.###....###..####..#..#
.#.#.#######...####.....###..#.##.###
#....#.#....##..##.#########.#.....#.
.#..###.#....#.###......##.#.##...###
###.#......#..###..##....##.###.....#
#.#.#.##.....#........#..##.#..#..#.#
#.......#.#..##.##..##..##.###..#....
#...#.######.###....######...##.##..#
##.#.#...#####.#.#...#..#..###....#.#
.####.#.#.##..#..#..#.#...#.#....#.##
..#.#..#....##.#.##.###.###....#...#.
.#..###.#..#..#.##......###..##...#..
.####..#...#....##..##......####.#.#.
###..####.##.....#...#..###.##.#..###
##.#.#.....#####.###.#.#.##.#...#..#.
#.#..#######.##.#.#..#.#.#.#.#####.##
...#.#.###..#..###.###..#..##......##
#.######..##..#####.#.#.##..##.##.###
.#.##...##....#.########.#..####....#
#..##.#.#...##.#....#..###..######.#.
........#.#..####..##...##.##...##.#.
#######..#.#.#...#...#..#.###.#.##.##
#.....#....###.......#..#####...##.#.
#.###.#.#..###.......##.....######.#.
#.###.#..##....#...####.#...#..#####.
#.###.#.###..#....#......#......#.###
#.....#..#..##.#.######.####...##..#.
#######.#...#.#.#..##....#.####...###`.trim().split("\n");

test("le QR du lanceur est celui que l'app aurait dessiné", () => {
  const rows = load("app/webos/qr.js").onyxQr(URL_IN_QR) as boolean[][];
  assert.deepEqual(Array.from(rows, (row) => Array.from(row, (dark) => (dark ? "#" : ".")).join("")), QR);
});

test("une adresse trop longue n'est pas dessinée de travers", () => {
  const { onyxQr } = load("app/webos/qr.js");
  assert.equal(onyxQr("a".repeat(85)), null);
  assert.equal(onyxQr("é"), null);
});

test("l'app, le lanceur et le Worker nomment le même passage", () => {
  const origin = "https://link.tsuky.ovh";
  assert.ok(read("app/lib/services/link_relay/link_box.dart").includes(`defaultValue: '${origin}'`));
  assert.ok(read("app/webos/link.js").includes(`var ORIGIN = '${origin}'`));
  assert.ok(read("link-relay/wrangler.jsonc").includes(`"pattern": "${origin.slice("https://".length)}"`));
});

test("le lanceur ouvre ce qu'un téléphone a fermé pour lui", async () => {
  const sockets: any[] = [];
  class Socket {
    sent: string[] = [];
    closed = false;
    onmessage: ((event: { data: unknown }) => void) | undefined;
    readonly url: string;
    constructor(url: string) {
      this.url = url;
      sockets.push(this);
    }
    send(text: string): void {
      this.sent.push(text);
    }
    close(): void {
      this.closed = true;
    }
  }
  const { onyxLink } = load("app/webos/link.js", {
    crypto: webcrypto, WebSocket: Socket, TextEncoder, TextDecoder, Uint8Array, ArrayBuffer,
    btoa, Promise, setTimeout, clearTimeout, setInterval, clearInterval,
  });
  assert.ok(onyxLink.supported());

  let received!: (letter: unknown) => void;
  const letter = new Promise<any>((resolve) => (received = resolve));
  const address = await new Promise<string>((resolve) => onyxLink.wait("TV LG", resolve, received));
  assert.ok(address.length <= 84, "tient dans le QR");

  const box = Buffer.from(new URLSearchParams(new URL(address).hash.slice(1)).get("r")!, "base64url");
  const id = box.subarray(0, 16).toString("base64url");
  const secret = sockets[0].url.split("/").at(-1);
  assert.equal(await boxId(secret), id);

  const content = { server: "https://onyx.example", token: "jeton", user: { id: 7, username: "zoé" } };
  const nonce = webcrypto.getRandomValues(new Uint8Array(12));
  const key = await webcrypto.subtle.importKey("raw", box.subarray(16), "AES-GCM", false, ["encrypt"]);
  const sealed = await webcrypto.subtle.encrypt(
    { name: "AES-GCM", iv: nonce, additionalData: Buffer.from(id) }, key, Buffer.from(JSON.stringify(content)));
  const message = Buffer.concat([nonce, new Uint8Array(sealed)]);
  sockets[0].onmessage({ data: message.buffer.slice(message.byteOffset, message.byteOffset + message.length) });

  assert.equal((await letter).token, "jeton");
  assert.deepEqual(sockets[0].sent, ["ok"]);
  assert.ok(sockets[0].closed);
  // Lu par `LauncherLink.parse` dans l'app.
  const fragment: string = onyxLink.fragment(content);
  assert.deepEqual(JSON.parse(Buffer.from(fragment.slice("#link=".length), "base64url").toString()),
    { token: "jeton", user: { id: 7, username: "zoé" } });
});

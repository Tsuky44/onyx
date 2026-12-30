import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";

import { Box, LETTER_TTL_MS, MAX_LETTER, type Bytes, type Letter, type Waiter } from "../src/box.ts";
import { Router, boxId } from "../src/router.ts";

const SECRET = Buffer.alloc(16, 7).toString("base64url");
const ID = await boxId(SECRET);
const letter = (fill = 1, length = 200): Bytes => new Uint8Array(length).fill(fill);

class Screen implements Waiter {
  received: Bytes[] = [];
  closed = false;
  dead = false;
  send(body: Bytes): void {
    if (this.dead) throw new Error("closed");
    this.received.push(body);
  }
  close(): void {
    this.closed = true;
  }
}

let now: number;
let held: Letter | undefined;
let box: Box;

beforeEach(() => {
  now = 1_800_000_000_000;
  held = undefined;
  box = new Box(
    {
      get: async () => held,
      put: async (value) => void (held = value),
      clear: async () => void (held = undefined),
    },
    () => now,
  );
});

test("un écran qui attend reçoit le message tout de suite", async () => {
  const screen = new Screen();
  const answer = await box.deposit(letter(), [screen]);
  assert.deepEqual(await answer.json(), { waiting: true });
  assert.deepEqual(screen.received, [letter()]);
});

test("un écran qui arrive après le téléphone reçoit le message", async () => {
  const answer = await box.deposit(letter(), []);
  assert.equal(answer.status, 200);
  assert.deepEqual(await answer.json(), { waiting: false });
  const late = new Screen();
  await box.join(late);
  assert.deepEqual(late.received, [letter()]);
});

test("une connexion morte ne perd pas le message", async () => {
  const dead = new Screen();
  dead.dead = true;
  assert.deepEqual(await (await box.deposit(letter(), [dead])).json(), { waiting: false });
  const back = new Screen();
  await box.join(back);
  assert.equal(back.received.length, 1);
});

test("le message reçu est effacé et l'écran raccroché", async () => {
  const screen = new Screen();
  await box.deposit(letter(), [screen]);
  await box.message("autre chose", [screen]);
  assert.ok(held);
  await box.message("ok", [screen]);
  assert.equal(held, undefined);
  assert.ok(screen.closed);
});

test("un seul message par boîte, mais le même peut être renvoyé", async () => {
  await box.deposit(letter(1), []);
  assert.equal((await box.deposit(letter(1), [])).status, 200);
  assert.equal((await box.deposit(letter(2), [])).status, 409);
});

test("un message périmé n'est plus remis", async () => {
  await box.deposit(letter(), []);
  now += LETTER_TTL_MS;
  const late = new Screen();
  await box.join(late);
  assert.equal(late.received.length, 0);
});

test("un message vide ou trop long est refusé", async () => {
  assert.equal((await box.deposit(letter(1, 0), [])).status, 400);
  assert.equal((await box.deposit(letter(1, MAX_LETTER + 1), [])).status, 413);
  assert.equal((await box.deposit(letter(1, MAX_LETTER), [])).status, 200);
});

// Les routes.

let calls: { id: string; request: Request }[];
let refused: string[];
const router = new Router({
  box: async (id, request) => {
    calls.push({ id, request });
    return Response.json({ waiting: true });
  },
  allow: async (key) => !refused.includes(key),
});
const ask = (path: string, init: RequestInit = {}) =>
  router.handle(new Request(`https://link.example${path}`, init), "1.2.3.4");

beforeEach(() => {
  calls = [];
  refused = [];
});

test("l'écran et le téléphone arrivent à la même boîte", async () => {
  await ask(`/v1/wait/${SECRET}`, { headers: { upgrade: "websocket" } });
  await ask(`/v1/boxes/${ID}`, { method: "POST", body: letter() });
  assert.deepEqual(calls.map((call) => call.id), [ID, ID]);
  assert.ok(!calls[0]!.request.url.includes(SECRET));
  assert.equal((await calls[1]!.request.arrayBuffer()).byteLength, 200);
});

test("connaître l'identifiant ne permet pas d'attendre à la place de l'écran", async () => {
  await ask(`/v1/wait/${ID}`, { headers: { upgrade: "websocket" } });
  assert.notEqual(calls[0]!.id, ID);
});

test("une adresse mal formée n'ouvre aucune boîte", async () => {
  for (const path of ["/v1/wait/court", `/v1/boxes/${ID}/x`, `/v2/boxes/${ID}`, `/v1/autre/${ID}`, "/v1/boxes/"]) {
    assert.equal((await ask(path, { method: "POST", body: "x" })).status, 404, path);
  }
  assert.equal((await ask(`/v1/wait/${SECRET}`)).status, 426);
  assert.equal((await ask(`/v1/boxes/${ID}`)).status, 405);
  assert.equal(calls.length, 0);
});

test("un appelant trop pressé est freiné avant d'atteindre une boîte", async () => {
  refused = ["wait:1.2.3.4", "post:1.2.3.4"];
  assert.equal((await ask(`/v1/wait/${SECRET}`, { headers: { upgrade: "websocket" } })).status, 429);
  assert.equal((await ask(`/v1/boxes/${ID}`, { method: "POST", body: "x" })).status, 429);
  assert.equal(calls.length, 0);
});

test("l'app web d'un téléphone peut déposer", async () => {
  const preflight = await ask(`/v1/boxes/${ID}`, { method: "OPTIONS" });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get("access-control-allow-origin"), "*");
  const answer = await ask(`/v1/boxes/${ID}`, { method: "POST", body: "x" });
  assert.equal(answer.headers.get("access-control-allow-origin"), "*");
});

test("l'appareil photo tombe sur une page qui explique, dans sa langue", async () => {
  const fr = await ask("/", { headers: { "accept-language": "fr-FR,fr" } });
  assert.match(await fr.text(), /Connecter un appareil/);
  const en = await ask("/", { headers: { "accept-language": "de" } });
  assert.match(await en.text(), /Connect a device/);
});

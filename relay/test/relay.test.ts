import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";

import { fromBase64, toBase64Url, utf8 } from "../src/bytes.ts";
import { Relay, type RelayOptions } from "../src/relay.ts";

const ORIGIN = "https://push.example";
const NOW = 1_800_000_000;
const TOKEN = "ab".repeat(32);
const SUBSCRIPTION = toBase64Url(new Uint8Array(16).fill(7));
const ES256 = { name: "ECDSA", hash: "SHA-256" };
const P256 = { name: "ECDSA", namedCurve: "P-256" };

type Keys = { pair: CryptoKeyPair; public: string };

async function newKeys(): Promise<Keys> {
  const pair = (await crypto.subtle.generateKey(P256, true, ["sign", "verify"])) as CryptoKeyPair;
  return { pair, public: toBase64Url(new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey))) };
}

async function vapid(keys: Keys, claims: object = {}): Promise<string> {
  const part = (value: object) => toBase64Url(utf8(JSON.stringify(value)));
  const signed = `${part({ typ: "JWT", alg: "ES256" })}.${part({ aud: ORIGIN, exp: NOW + 3600, ...claims })}`;
  const signature = await crypto.subtle.sign(ES256, keys.pair.privateKey, utf8(signed));
  return `vapid t=${signed}.${toBase64Url(new Uint8Array(signature))}, k=${keys.public}`;
}

const apple = await newKeys();
const applePem = `-----BEGIN PRIVATE KEY-----\n${Buffer.from(
  await crypto.subtle.exportKey("pkcs8", apple.pair.privateKey),
).toString("base64")}\n-----END PRIVATE KEY-----\n`;
const server = await newKeys();

let sent: Request[];
let answer: () => Response;
let stored: string | null;
let logs: string[];
let now: number;
let refused: string[];

function newRelay(overrides: Partial<RelayOptions> = {}): Relay {
  return new Relay({
    apple: { key: applePem, keyId: "KEY1234567", teamId: "TEAM123456", topic: "com.tsuky.onyx" },
    sealKey: Buffer.alloc(32, 1).toString("base64"),
    tokens: { get: async () => stored, put: async (token) => void (stored = token) },
    allow: async (key) => !refused.some((prefix) => key.startsWith(prefix)),
    fetch: async (request) => {
      sent.push(request);
      return answer();
    },
    now: () => now,
    log: (message) => void logs.push(message),
    ...overrides,
  });
}

beforeEach(() => {
  sent = [];
  stored = null;
  logs = [];
  now = NOW;
  refused = [];
  answer = () => new Response(null, { status: 200 });
});

const post = (url: string, body: BodyInit, headers: Record<string, string> = {}) =>
  new Request(url, { method: "POST", body, headers });

async function subscribe(relay: Relay, fields: object = {}): Promise<Response> {
  const body = { token: TOKEN, server_key: server.public, subscription: SUBSCRIPTION, ...fields };
  return relay.handle(post(`${ORIGIN}/v1/subscriptions`, JSON.stringify(body)), "ip");
}

async function endpointOf(relay: Relay, fields: object = {}): Promise<string> {
  const response = await subscribe(relay, fields);
  assert.equal(response.status, 201);
  return ((await response.json()) as { endpoint: string }).endpoint;
}

async function push(relay: Relay, endpoint: string, options: { from?: Keys; claims?: object; body?: Uint8Array<ArrayBuffer>; headers?: Record<string, string> } = {}): Promise<Response> {
  return relay.handle(
    post(endpoint, options.body ?? utf8("fermé"), {
      authorization: await vapid(options.from ?? server, options.claims),
      "content-encoding": "aes128gcm",
      ttl: "86400",
      urgency: "high",
      ...options.headers,
    }),
    "ip",
  );
}

test("un message du serveur arrive à Apple, toujours fermé", async () => {
  const relay = newRelay();
  const response = await push(relay, await endpointOf(relay));
  assert.equal(response.status, 201);

  const request = sent[0]!;
  assert.equal(request.url, `https://api.push.apple.com/3/device/${TOKEN}`);
  assert.equal(request.headers.get("apns-topic"), "com.tsuky.onyx");
  assert.equal(request.headers.get("apns-push-type"), "alert");
  assert.equal(request.headers.get("apns-priority"), "10");
  assert.equal(request.headers.get("apns-expiration"), String(NOW + 86400));
  const payload = JSON.parse(await request.text());
  assert.equal(payload.aps["mutable-content"], 1);
  assert.equal(payload.aps.alert["loc-key"], "PUSH_FALLBACK");
  assert.equal(payload.s, SUBSCRIPTION);
  assert.equal(new TextDecoder().decode(fromBase64(payload.m)!), "fermé");
});

test("une étape remplace la précédente sur place, sauf nom illisible", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  const code = "aZ09_-".padEnd(32, "x");
  const cases: [Record<string, string>, string | null][] = [
    [{ topic: code }, code],
    [{}, null],
    [{ topic: `${code}x` }, null],
    [{ topic: "request:movie:603" }, null],
  ];
  for (const [headers, expected] of cases) {
    assert.equal((await push(relay, endpoint, { headers })).status, 201);
    assert.equal(sent.at(-1)!.headers.get("apns-collapse-id"), expected);
  }
});

test("le jeton Apple est signé par la clé du projet, et partagé 45 minutes", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  await push(relay, endpoint);
  const bearer = () => sent.at(-1)!.headers.get("authorization")!.replace("bearer ", "");
  const first = bearer();
  const [head, body, signature] = first.split(".") as [string, string, string];
  assert.deepEqual(JSON.parse(Buffer.from(head, "base64url").toString()), { alg: "ES256", kid: "KEY1234567" });
  assert.deepEqual(JSON.parse(Buffer.from(body, "base64url").toString()), { iss: "TEAM123456", iat: NOW });
  assert.ok(await crypto.subtle.verify(ES256, apple.pair.publicKey, fromBase64(signature)!, utf8(`${head}.${body}`)));

  // Une autre instance du Worker reprend le même.
  now = NOW + 40 * 60;
  await push(newRelay(), endpoint, { claims: { exp: now + 60 } });
  assert.equal(bearer(), first);
  now = NOW + 46 * 60;
  await push(relay, endpoint, { claims: { exp: now + 60 } });
  assert.notEqual(bearer(), first);
});

test("l'adresse d'un appareil ne sert à rien à un autre serveur", async () => {
  const relay = newRelay();
  const response = await push(relay, await endpointOf(relay), { from: await newKeys() });
  assert.equal(response.status, 403);
  assert.equal(sent.length, 0);
});

test("une signature qui ne vaut rien est refusée sans désabonner", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  const stranger = await newKeys();
  const forged = (await vapid(stranger)).replace(stranger.public, server.public);
  const cases: [string, Record<string, string>, object?][] = [
    ["signée par un autre", { authorization: forged }],
    ["absente", { authorization: "" }],
    ["périmée", {}, { exp: NOW - 1 }],
    ["trop longue", {}, { exp: NOW + 25 * 3600 }],
    ["pour un autre service", {}, { aud: "https://fcm.googleapis.com" }],
  ];
  for (const [name, headers, claims] of cases) {
    // 401 et non 403 : le serveur Onyx oublie l'appareil sur 403.
    assert.equal((await push(relay, endpoint, { headers, claims })).status, 401, name);
  }
  assert.equal(sent.length, 0);
});

test("une adresse inventée ou retouchée est inconnue", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  const last = endpoint.at(-10) === "A" ? "B" : "A";
  const touched = endpoint.slice(0, -10) + last + endpoint.slice(-9);
  for (const address of [touched, `${ORIGIN}/v1/push/abc`, `${ORIGIN}/v1/push/`, `${ORIGIN}/v1/push/%%%`]) {
    assert.equal((await push(relay, address)).status, 404, address);
  }
  assert.equal((await push(newRelay({ sealKey: Buffer.alloc(32, 2).toString("base64") }), endpoint)).status, 404);
});

test("l'adresse ne montre pas le jeton de l'appareil", async () => {
  const sealed = (await endpointOf(newRelay())).split("/").at(-1)!;
  assert.ok(!Buffer.from(sealed, "base64url").toString("hex").includes(TOKEN));
});

test("une app lancée par Xcode passe par le service d'essai d'Apple", async () => {
  const relay = newRelay();
  await push(relay, await endpointOf(relay, { sandbox: true }));
  assert.equal(new URL(sent[0]!.url).host, "api.sandbox.push.apple.com");
});

test("la réponse d'Apple devient un code du Web Push", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  const cases: [number, string, number][] = [
    [410, "Unregistered", 410],
    [400, "BadDeviceToken", 410],
    // Notre réglage, pas l'appareil : surtout pas 403, 404 ni 410.
    [403, "InvalidProviderToken", 502],
    [429, "TooManyRequests", 429],
    [500, "InternalServerError", 503],
  ];
  for (const [status, reason, expected] of cases) {
    answer = () => Response.json({ reason }, { status });
    assert.equal((await push(relay, endpoint)).status, expected, reason);
  }
  assert.deepEqual(logs, [
    "apns answered 403 InvalidProviderToken",
    "apns answered 429 TooManyRequests",
    "apns answered 500 InternalServerError",
  ]);
  answer = () => {
    throw new Error("connection refused");
  };
  assert.equal((await push(relay, endpoint)).status, 503);
});

test("un message trop long pour Apple est refusé, le plus long admis passe", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  assert.equal((await push(relay, endpoint, { body: new Uint8Array(2900) })).status, 201);
  assert.ok((await sent[0]!.text()).length <= 4096);
  for (const size of [3000, 5000]) {
    assert.equal((await push(relay, endpoint, { body: new Uint8Array(size) })).status, 413);
  }
  assert.equal((await push(relay, endpoint, { body: new Uint8Array(0) })).status, 400);
});

test("les demandes trop nombreuses sont refusées", async () => {
  const relay = newRelay();
  const endpoint = await endpointOf(relay);
  refused = ["push:"];
  assert.equal((await push(relay, endpoint)).status, 429);
  refused = ["subscribe:ip"];
  assert.equal((await subscribe(relay)).status, 429);
});

test("un abonnement incomplet est refusé", async () => {
  const relay = newRelay();
  const cases: object[] = [
    { token: "pas du hexa" },
    { token: "" },
    { token: "ab".repeat(200) },
    { server_key: "AAAA" },
    // La bonne taille, mais pas un point de la courbe.
    { server_key: toBase64Url(new Uint8Array(65).fill(4)) },
    { subscription: "AAAA" },
    { subscription: undefined },
  ];
  for (const fields of cases) assert.equal((await subscribe(relay, fields)).status, 400, JSON.stringify(fields));
  for (const body of ["", "null", "[]", "{", "x".repeat(3000)]) {
    assert.equal((await relay.handle(post(`${ORIGIN}/v1/subscriptions`, body), "ip")).status, 400);
  }
});

test("le reste n'existe pas", async () => {
  const relay = newRelay();
  assert.equal((await relay.handle(new Request(`${ORIGIN}/health`), "ip")).status, 200);
  assert.equal((await relay.handle(new Request(`${ORIGIN}/v1/subscriptions`), "ip")).status, 404);
  assert.equal((await relay.handle(post(`${ORIGIN}/autre`, "x"), "ip")).status, 404);
});

test("une activité en direct part en clair, et ne porte que des nombres", async () => {
  const relay = newRelay();
  const answered = await subscribe(relay, { live: true });
  const { endpoint, live } = (await answered.json()) as { endpoint: string; live: boolean };
  assert.equal(live, true);
  const state = { event: "update", progress: 64, step: "download", eta: NOW + 540 };
  const response = await push(relay, endpoint, { body: utf8(JSON.stringify(state)) });
  assert.equal(response.status, 201);
  const request = sent[0]!;
  assert.equal(request.headers.get("apns-push-type"), "liveactivity");
  assert.equal(request.headers.get("apns-topic"), "com.tsuky.onyx.push-type.liveactivity");
  const { aps } = JSON.parse(await request.text());
  assert.deepEqual(aps["content-state"], { progress: 64, step: "download", eta: NOW + 540, at: NOW });
  assert.equal(aps.event, "update");
  assert.equal(aps.timestamp, NOW);
});

const ITEM = { id: "AbCdEfGhIj-_", progress: 40, step: "download", eta: NOW + 60, card: "Ab_-".repeat(30) };

async function liveAps(state: object): Promise<Record<string, any>> {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  const before = sent.length;
  assert.equal((await push(relay, endpoint, { body: utf8(JSON.stringify(state)) })).status, 201);
  return JSON.parse(await sent[before]!.text()).aps;
}

test("la carte commune porte chaque demande, sous un code", async () => {
  const state = { event: "update", progress: 70, step: "download", eta: NOW + 60 };
  const items = [ITEM, { ...ITEM, progress: 100, step: "ready", eta: null }];
  const aps = await liveAps({ ...state, items: [{ ...items[0], title: "Les Marées noires" }, items[1]], more: 2 });
  assert.deepEqual(aps["content-state"], { progress: 70, step: "download", eta: NOW + 60, at: NOW, items, more: 2 });
  assert.equal(aps.alert, undefined);
});

test("une demande de travers ne passe pas", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  for (const items of [
    [{ ...ITEM, id: "Les Marées noires" }],
    [{ ...ITEM, id: "request:movie:603" }],
    [{ ...ITEM, step: "Dune" }],
    [{ ...ITEM, progress: 200 }],
    [{ ...ITEM, eta: "hier" }],
    [{ ...ITEM, card: "Les Marées noires, un film de quarante lettres et plus" }],
    [{ ...ITEM, card: "a".repeat(601) }],
    [null],
    Array(5).fill(ITEM),
    "non",
  ]) {
    const state = { event: "update", progress: 10, step: "download", eta: null, items };
    assert.equal((await push(relay, endpoint, { body: utf8(JSON.stringify(state)) })).status, 400);
  }
  assert.equal(sent.length, 0);
});

test("une demande prête sonne sur la carte, qui s'en va ensuite", async () => {
  const ready = { progress: 100, step: "ready", eta: null };
  const aps = await liveAps({ event: "update", ...ready, alert: "ready" });
  assert.equal(aps.alert.title["loc-key"], "LIVE_READY_TITLE");
  assert.equal(aps.alert.sound, "default");
  assert.equal((await liveAps({ event: "update", ...ready, alert: "Les Marées noires" })).alert, undefined);
  assert.equal((await liveAps({ event: "end", ...ready }))["dismissal-date"], NOW + 900);
  assert.equal((await liveAps({ event: "end", progress: 0, step: "none", eta: null }))["dismissal-date"], NOW);
});

test("une activité en direct refuse un titre, ou un pourcentage impossible", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  for (const state of [
    { event: "update", progress: 10, step: "Les Marées noires", eta: null },
    { event: "update", progress: 101, step: "download", eta: null },
    { event: "start", progress: 10, step: "download", eta: null },
  ]) {
    assert.equal((await push(relay, endpoint, { body: utf8(JSON.stringify(state)) })).status, 400);
  }
  assert.equal(sent.length, 0);
});

/** La forme d'un contenu `aes128gcm` : seul l'appareil en lit davantage. */
function sealedCard(size: number): string {
  const bytes = new Uint8Array(size).fill(9);
  bytes[20] = 65;
  return toBase64Url(bytes);
}

test("une activité se lance app fermée, sa carte restant chiffrée", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  // La plus grosse carte que le serveur envoie (maxLiveCard).
  const sealed = sealedCard(400 + 103);
  const start = { event: "start", progress: 5, step: "download", eta: null, sealed, items: Array(4).fill(ITEM), title: "Les Marées noires" };
  assert.equal((await push(relay, endpoint, { body: utf8(JSON.stringify(start)) })).status, 201);
  const text = await sent[0]!.text();
  assert.ok(!text.includes("Marées"));
  assert.ok(text.length <= 4096);
  const { aps } = JSON.parse(text);
  assert.equal(aps.event, "start");
  assert.equal(aps["attributes-type"], "OnyxLiveActivity");
  assert.deepEqual(aps.attributes, { sealed: { s: SUBSCRIPTION, m: sealed } });
  assert.equal(aps["input-push-token"], 1);
  assert.equal(aps["stale-date"], NOW + 900);
  assert.ok(aps.alert.title["loc-key"]);
});

test("une carte laissée en clair ne se lance pas", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  const clear = toBase64Url(utf8(JSON.stringify({ title: "Les Marées noires", filler: "x".repeat(200) })));
  for (const sealed of [undefined, "", clear, sealedCard(40), 12]) {
    const start = { event: "start", progress: 5, step: "download", eta: null, sealed };
    assert.equal((await push(relay, endpoint, { body: utf8(JSON.stringify(start)) })).status, 400);
  }
  assert.equal(sent.length, 0);
});

test("un pourcentage qui avance ne puise pas dans le quota d'Apple", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  const body = utf8(JSON.stringify({ event: "update", progress: 6, step: "download", eta: null }));
  for (const [urgency, priority] of [["low", "5"], ["high", "10"]] as const) {
    await push(relay, endpoint, { body, headers: { urgency } });
    assert.equal(sent.at(-1)!.headers.get("apns-priority"), priority);
  }
});

test("un titre glissé dans l'état d'une activité ne sort pas du relais", async () => {
  const relay = newRelay();
  const { endpoint } = (await (await subscribe(relay, { live: true })).json()) as { endpoint: string };
  await push(relay, endpoint, {
    body: utf8(JSON.stringify({ event: "end", progress: 100, step: "ready", eta: null, title: "Les Marées noires" })),
  });
  assert.ok(!(await sent[0]!.text()).includes("Marées"));
});

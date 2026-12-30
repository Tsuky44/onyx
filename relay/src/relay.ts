// Le relais : deux routes, aucune base de données. Ce que Cloudflare fournit
// arrive par RelayOptions (worker.ts), pour que les tests tournent sans lui.

import { type AppleKey, applePayload, appleRequest, livePayload, MAX_PAYLOAD, ProviderToken, pushStatus, type TokenStore } from "./apns.ts";
import { fromBase64 } from "./bytes.ts";
import { type Device, MAX_TOKEN_BYTES, seal, sealKey, SERVER_KEY_BYTES, SUBSCRIPTION_BYTES, unseal } from "./seal.ts";
import { checkSender, importServerKey } from "./vapid.ts";

export interface RelayOptions {
  apple: AppleKey;
  /** 32 octets en base64. La changer oblige chaque iPhone à se réabonner. */
  sealKey: string;
  tokens: TokenStore;
  /** Faux quand `key` a trop demandé. */
  allow(key: string): Promise<boolean>;
  fetch(request: Request): Promise<Response>;
  /** En secondes. */
  now(): number;
  log(message: string): void;
}

const PUSH_PATH = "/v1/push/";
/** Au-delà, le JSON d'Apple déborderait de toute façon. */
const MAX_MESSAGE = 3072;
const MAX_SUBSCRIPTION_BODY = 2048;
const MAX_TTL = 28 * 24 * 60 * 60;
/** Le `Topic` du Web Push (RFC 8030, 5.4) : ce que le message remplace. */
const TOPIC = /^[A-Za-z0-9_-]{1,32}$/;

export class Relay {
  readonly #options: RelayOptions;
  readonly #token: ProviderToken;
  #key: Promise<CryptoKey> | null = null;

  constructor(options: RelayOptions) {
    this.#options = options;
    this.#token = new ProviderToken(options.apple, options.tokens);
  }

  async handle(request: Request, client: string): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/health") return new Response("ok");
    if (request.method !== "POST") return refuse(404, "not_found");
    if (url.pathname === "/v1/subscriptions") return this.#subscribe(request, url.origin, client);
    if (url.pathname.startsWith(PUSH_PATH)) {
      return this.#push(request, url.origin, url.pathname.slice(PUSH_PATH.length));
    }
    return refuse(404, "not_found");
  }

  /** L'app échange son jeton Apple contre une adresse à donner à son serveur. */
  async #subscribe(request: Request, origin: string, client: string): Promise<Response> {
    if (!(await this.#options.allow(`subscribe:${client}`))) return refuse(429, "too_many_requests");
    const body = await readAtMost(request, MAX_SUBSCRIPTION_BODY);
    const device = body && (await readDevice(body));
    if (!device) return refuse(400, "invalid_subscription");
    const endpoint = origin + PUSH_PATH + (await seal(await this.#sealKey(), device));
    // `live` est redit : un relais d'avant l'ignorerait, et ferait sonner le
    // téléphone à chaque pourcent.
    return Response.json({ endpoint, live: device.live }, { status: 201 });
  }

  /** Un envoi Web Push (RFC 8030), dont le contenu reste fermé. */
  async #push(request: Request, origin: string, address: string): Promise<Response> {
    const device = await unseal(await this.#sealKey(), address);
    if (!device) return refuse(404, "unknown_subscription");
    const now = this.#options.now();
    const sender = await checkSender(request.headers.get("authorization"), device.server, origin, now);
    if (sender === "foreign") return refuse(403, "wrong_server_key");
    if (sender === "invalid") return refuse(401, "invalid_signature");
    const encoding = request.headers.get("content-encoding");
    if (!device.live && encoding !== "aes128gcm") return refuse(415, "aes128gcm_only");
    // Par appareil et non par serveur : un serveur a autant d'appareils qu'il
    // veut, un téléphone n'a pas à sonner trente fois par minute.
    if (!(await this.#options.allow(`push:${await fingerprint(device)}`))) return refuse(429, "too_many_requests");
    const message = await readAtMost(request, MAX_MESSAGE);
    if (!message) return refuse(413, "message_too_long");
    if (message.length === 0) return refuse(400, "empty_message");
    const payload = device.live ? livePayload(device, message, now) : applePayload(device, message);
    if (payload === null) return refuse(400, "invalid_live_state");
    if (payload.length > MAX_PAYLOAD) return refuse(413, "message_too_long");
    return this.#deliver(request, device, payload, now);
  }

  async #deliver(request: Request, device: Device, payload: string, now: number): Promise<Response> {
    const ttl = Math.min(Math.max(Number.parseInt(request.headers.get("ttl") ?? "0", 10) || 0, 0), MAX_TTL);
    const urgency = request.headers.get("urgency") ?? "normal";
    const topic = request.headers.get("topic") ?? "";
    let answer: Response;
    try {
      answer = await this.#options.fetch(
        appleRequest(device, payload, {
          token: await this.#token.get(now),
          topic: this.#options.apple.topic,
          // 0 : Apple essaie une fois et ne garde rien, comme un TTL de 0.
          expires: ttl === 0 ? 0 : now + ttl,
          urgent: urgency === "high" || urgency === "normal",
          replaces: !device.live && TOPIC.test(topic) ? topic : null,
        }),
      );
    } catch (error) {
      this.#options.log(`apns unreachable: ${error instanceof Error ? error.message : "unknown error"}`);
      return refuse(503, "apple_unreachable");
    }
    const reason = await appleReason(answer);
    const status = pushStatus(answer.status, reason);
    if (status === 201) return new Response(null, { status });
    // Jamais le jeton ni l'adresse : la raison suffit à trouver un mauvais réglage.
    if (status !== 410) this.#options.log(`apns answered ${answer.status} ${reason}`);
    return refuse(status, status === 410 ? "gone" : "apple_refused");
  }

  #sealKey(): Promise<CryptoKey> {
    return (this.#key ??= sealKey(this.#options.sealKey));
  }
}

async function readDevice(body: Uint8Array): Promise<Device | null> {
  let value: { token?: unknown; server_key?: unknown; subscription?: unknown; sandbox?: unknown; live?: unknown } | null;
  try {
    value = JSON.parse(new TextDecoder().decode(body));
  } catch {
    // N'importe qui peut appeler : l'appelant répond 400.
    return null;
  }
  if (typeof value?.token !== "string" || !/^([0-9a-f]{2})+$/i.test(value.token)) return null;
  const token = Uint8Array.from(value.token.match(/../g) ?? [], (pair) => Number.parseInt(pair, 16));
  if (token.length > MAX_TOKEN_BYTES) return null;
  if (typeof value.server_key !== "string" || typeof value.subscription !== "string") return null;
  const server = fromBase64(value.server_key);
  const subscription = fromBase64(value.subscription);
  if (server?.length !== SERVER_KEY_BYTES || !(await importServerKey(server))) return null;
  if (subscription?.length !== SUBSCRIPTION_BYTES) return null;
  return { token, server, subscription, sandbox: value.sandbox === true, live: value.live === true };
}

/** Null au-delà de `limit`, sans lire la suite. */
async function readAtMost(request: Request, limit: number): Promise<Uint8Array<ArrayBuffer> | null> {
  const out = new Uint8Array(limit);
  let length = 0;
  for await (const chunk of (request.body ?? []) as AsyncIterable<Uint8Array>) {
    if (length + chunk.length > limit) return null;
    out.set(chunk, length);
    length += chunk.length;
  }
  return out.slice(0, length);
}

/** De quoi compter les envois vers un appareil sans écrire son jeton ailleurs. */
async function fingerprint(device: Device): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", device.token);
  return Array.from(new Uint8Array(digest, 0, 16), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function appleReason(answer: Response): Promise<string> {
  if (answer.status === 200) return "";
  try {
    const { reason } = (await answer.json()) as { reason?: unknown };
    return typeof reason === "string" ? reason : "";
  } catch {
    // Une page d'erreur d'un intermédiaire : le code suffit.
    return "";
  }
}

function refuse(status: number, error: string): Response {
  return Response.json({ error }, { status });
}

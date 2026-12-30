// La remise à Apple (APNs, HTTP/2, jeton signé par la clé du projet).

import { type Bytes, fromBase64, toBase64, toBase64Url, utf8 } from "./bytes.ts";
import type { Device } from "./seal.ts";

export interface AppleKey {
  /** Le contenu du fichier .p8. */
  key: string;
  keyId: string;
  teamId: string;
  /** L'identifiant de l'app. */
  topic: string;
}

/** Où garder le jeton d'une exécution à l'autre. */
export interface TokenStore {
  get(): Promise<string | null>;
  put(token: string, seconds: number): Promise<void>;
}

/** Apple refuse un jeton de plus d'une heure, et d'en changer avant 20 minutes. */
const TOKEN_LIFE = 45 * 60;
/** La limite d'Apple pour le JSON entier. */
export const MAX_PAYLOAD = 4096;

/**
 * Le jeton qui prouve à Apple que l'envoi vient de l'éditeur de l'app.
 *
 * Gardé en mémoire puis dans `store` : Cloudflare lance autant d'instances
 * qu'il veut, et Apple répond `TooManyProviderTokenUpdates` si chacune
 * arrive avec le sien.
 */
export class ProviderToken {
  #current: { text: string; issued: number } | null = null;
  readonly #apple: AppleKey;
  readonly #store: TokenStore;

  constructor(apple: AppleKey, store: TokenStore) {
    this.#apple = apple;
    this.#store = store;
  }

  async get(now: number): Promise<string> {
    if (this.#fresh(now)) return this.#current!.text;
    const saved = await this.#store.get();
    const issued = saved ? issuedAt(saved) : null;
    if (saved && issued !== null) {
      this.#current = { text: saved, issued };
      if (this.#fresh(now)) return saved;
    }
    const text = await this.#sign(now);
    this.#current = { text, issued: now };
    await this.#store.put(text, TOKEN_LIFE);
    return text;
  }

  #fresh(now: number): boolean {
    return this.#current !== null && now - this.#current.issued < TOKEN_LIFE;
  }

  async #sign(now: number): Promise<string> {
    const der = fromBase64(this.#apple.key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""));
    if (!der) throw new Error("APNS_KEY is not a .p8 file");
    const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
    const encode = (value: object) => toBase64Url(utf8(JSON.stringify(value)));
    const signed = `${encode({ alg: "ES256", kid: this.#apple.keyId })}.${encode({ iss: this.#apple.teamId, iat: now })}`;
    const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, utf8(signed));
    return `${signed}.${toBase64Url(new Uint8Array(signature))}`;
  }
}

function issuedAt(token: string): number | null {
  const claims = fromBase64(token.split(".")[1] ?? "");
  if (!claims) return null;
  const issued: unknown = JSON.parse(new TextDecoder().decode(claims)).iat;
  return typeof issued === "number" ? issued : null;
}

/**
 * Ce que l'iPhone reçoit. L'extension de l'app ouvre `m` et remplace le texte ;
 * si elle n'y arrive pas, iOS montre le texte neutre de l'app
 * (`PUSH_FALLBACK`, dans Localizable.strings).
 */
export function applePayload(device: Device, message: Bytes): string {
  return JSON.stringify({
    aps: {
      alert: { title: "Onyx", "loc-key": "PUSH_FALLBACK" },
      sound: "default",
      "mutable-content": 1,
    },
    s: toBase64Url(device.subscription),
    m: toBase64(message),
  });
}

/** L'état d'une activité en direct (OnyxLiveActivity.swift). */
export interface LiveState {
  /** De 0 à 100. */
  progress: number;
  /** Une étape que l'app nomme dans sa langue. */
  step: string;
  /** L'arrivée prévue, en secondes Unix ; null quand rien ne la dit. */
  eta: number | null;
  /** L'heure de cet état : le téléphone fait avancer la barre à partir d'elle. */
  at: number;
}

/** Une étape est un nom de code, jamais un texte : le relais ne porte pas de titre. */
const STEP = /^[a-z_]{1,24}$/;

/** Le début d'un contenu `aes128gcm` : le sel, puis la taille de la clé. */
const SEALED_KEY_LENGTH = 20;
const SEALED_MIN = 21 + 65 + 16;

/** Vrai pour une carte chiffrée ; un titre laissé en clair ne passe pas. */
function isSealed(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const bytes = fromBase64(value);
  return bytes !== null && bytes.length > SEALED_MIN && bytes[SEALED_KEY_LENGTH] === 65;
}

/**
 * L'écran verrouillé et la Dynamic Island. iOS n'appelle aucun code de l'app :
 * ce contenu ne peut pas être fermé. Il se borne donc à des nombres, le titre
 * et l'affiche restant sur le téléphone. Null pour tout autre contenu.
 *
 * `start` lance l'activité app fermée. Sa carte est chiffrée pour l'appareil,
 * dont l'extension la déchiffre au moment de dessiner (OnyxLiveWidget.swift).
 */
export function livePayload(device: Device, message: Bytes, now: number): string | null {
  let value: { event?: unknown; progress?: unknown; step?: unknown; eta?: unknown; sealed?: unknown } | null;
  try {
    value = JSON.parse(new TextDecoder().decode(message));
  } catch {
    // L'appelant répond 400.
    return null;
  }
  if (value?.event !== "start" && value?.event !== "update" && value?.event !== "end") return null;
  if (!Number.isInteger(value.progress) || (value.progress as number) < 0 || (value.progress as number) > 100) return null;
  if (typeof value.step !== "string" || !STEP.test(value.step)) return null;
  if (value.eta !== null && !Number.isInteger(value.eta)) return null;
  if (value.event === "start" && !isSealed(value.sealed)) return null;
  const state = { progress: value.progress, step: value.step, eta: value.eta, at: now } as LiveState;
  return JSON.stringify({
    aps: {
      timestamp: now,
      event: value.event,
      "content-state": state,
      // Sans nouvelle au bout d'un quart d'heure, l'app le dit au lieu de
      // montrer un pourcentage qui n'avance plus.
      ...(value.event === "end" ? { "dismissal-date": now + 30 * 60 } : { "stale-date": now + 15 * 60 }),
      ...(value.event === "start" ? liveStart(device, value.sealed as string) : {}),
    },
  });
}

/** Ce qu'Apple demande de plus pour lancer une activité. */
function liveStart(device: Device, sealed: string): object {
  return {
    "attributes-type": "OnyxLiveActivity",
    attributes: { sealed: { s: toBase64Url(device.subscription), m: sealed } },
    // iOS 18 : l'app reçoit l'adresse qui fera avancer l'activité.
    "input-push-token": 1,
    // Apple l'exige. Un texte neutre de l'app : le titre est dans la carte.
    alert: { title: { "loc-key": "LIVE_STARTED_TITLE" }, body: { "loc-key": "LIVE_STARTED_BODY" }, sound: "default" },
  };
}

export function appleRequest(
  device: Device,
  payload: string,
  options: { token: string; topic: string; expires: number; urgent: boolean; replaces: string | null },
): Request {
  const host = device.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  const token = Array.from(device.token, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return new Request(`https://${host}/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${options.token}`,
      "apns-topic": device.live ? `${options.topic}.push-type.liveactivity` : options.topic,
      "apns-push-type": device.live ? "liveactivity" : "alert",
      "apns-priority": options.urgent ? "10" : "5",
      "apns-expiration": String(options.expires),
      // iOS met à jour sur place la notification du même nom.
      ...(options.replaces ? { "apns-collapse-id": options.replaces } : {}),
      "content-type": "application/json",
    },
    body: payload,
  });
}

/** Les raisons d'Apple qui disent que l'appareil n'existe plus pour cette app. */
const GONE = new Set(["BadDeviceToken", "DeviceTokenNotForTopic", "ExpiredToken", "Unregistered"]);

/**
 * La réponse d'Apple, dans les codes du Web Push. Jamais 403 : c'est le nôtre
 * pour « autre serveur », et le serveur Onyx oublie alors l'appareil. Une clé
 * Apple mal réglée effacerait tous les iPhone.
 */
export function pushStatus(status: number, reason: string): number {
  if (status === 200) return 201;
  if (status === 410 || GONE.has(reason)) return 410;
  if (status === 413) return 413;
  if (status === 429) return 429;
  return status >= 500 ? 503 : 502;
}

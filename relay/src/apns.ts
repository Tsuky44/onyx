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
      // La carte de l'appui long (NoticeContent). L'extension la redit, mais
      // iOS peut choisir sa vue d'après le message d'origine.
      category: "onyx_notice",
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
  /** Chaque demande de la carte, sous un code que seul le téléphone comprend. */
  items?: LiveItem[];
  /** Les demandes qui n'y tiennent pas. */
  more?: number;
}

interface LiveItem {
  id: string;
  progress: number;
  step: string;
  eta: number | null;
  /** Son titre, chiffré pour l'extension qui dessine (`sealTitle`, server/push). */
  card?: string;
}

/** Une étape est un nom de code, jamais un texte : le relais ne porte pas de titre. */
const STEP = /^[a-z_]{1,24}$/;
/** 9 octets en base64url (`liveID`, server/push) : trop court pour un titre. */
const ITEM = /^[A-Za-z0-9_-]{12}$/;
const MAX_ITEMS = 4;
/** Un titre `AES-GCM` en base64url. Une espace ou un accent le trahit en clair. */
const CARD = /^[A-Za-z0-9_-]{40,600}$/;

const isPercent = (value: unknown): value is number =>
  Number.isInteger(value) && (value as number) >= 0 && (value as number) <= 100;
const isStep = (value: unknown): value is string => typeof value === "string" && STEP.test(value);
const isTime = (value: unknown): value is number | null => value === null || Number.isInteger(value);

/** Les champs connus d'une demande, ou null. Un titre glissé là ne passe pas. */
function liveItem(value: unknown): LiveItem | null {
  const item = value as Partial<Record<keyof LiveItem, unknown>> | null;
  if (typeof item?.id !== "string" || !ITEM.test(item.id)) return null;
  if (!isPercent(item.progress) || !isStep(item.step)) return null;
  const { eta = null, card } = item;
  if (!isTime(eta) || (card !== undefined && (typeof card !== "string" || !CARD.test(card)))) return null;
  return { id: item.id, progress: item.progress, step: item.step, eta, ...(card ? { card } : {}) };
}

/** Undefined quand le serveur n'en envoie pas ; null quand l'une est refusée. */
function liveItems(value: unknown): LiveItem[] | undefined | null {
  if (value === undefined) return undefined;
  if (!Array.isArray(value) || value.length > MAX_ITEMS) return null;
  const items = value.map(liveItem);
  return items.every((item) => item !== null) ? items : null;
}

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
 * ce contenu ne peut pas être fermé. Il se borne donc à des nombres et à des
 * titres chiffrés par le serveur. Null pour tout autre contenu.
 *
 * `start` lance l'activité app fermée. Sa carte est chiffrée pour l'appareil,
 * et l'app, qu'iOS réveille, l'ouvre pour l'extension qui dessine
 * (LiveActivities.swift).
 */
export function livePayload(device: Device, message: Bytes, now: number): string | null {
  let value: Partial<Record<"event" | "progress" | "step" | "eta" | "sealed" | "items" | "more" | "alert", unknown>> | null;
  try {
    value = JSON.parse(new TextDecoder().decode(message));
  } catch {
    // L'appelant répond 400.
    return null;
  }
  if (value?.event !== "start" && value?.event !== "update" && value?.event !== "end") return null;
  if (!isPercent(value.progress) || !isStep(value.step) || !isTime(value.eta)) return null;
  if (value.event === "start" && !isSealed(value.sealed)) return null;
  const items = liveItems(value.items);
  if (items === null) return null;
  const state: LiveState = {
    progress: value.progress,
    step: value.step,
    eta: value.eta,
    at: now,
    ...(items ? { items } : {}),
    ...(Number.isInteger(value.more) && (value.more as number) > 0 ? { more: value.more as number } : {}),
  };
  return JSON.stringify({
    aps: {
      timestamp: now,
      event: value.event,
      "content-state": state,
      // Sans nouvelle au bout d'un quart d'heure, l'app le dit au lieu de
      // montrer un pourcentage qui n'avance plus.
      ...(value.event === "end" ? { "dismissal-date": now + farewell(value.step) } : { "stale-date": now + 15 * 60 }),
      ...(value.event === "start" ? liveStart(device, value.sealed as string) : liveAlert(value.alert)),
    },
  });
}

/** Ce qu'une carte finie reste sur l'écran verrouillé. Annulée, elle part aussitôt. */
function farewell(step: string): number {
  return step === "ready" || step === "failed" ? 15 * 60 : 0;
}

/**
 * La fin d'une demande fait sonner sa carte, à la place d'une notification.
 * Textes neutres de l'app : le titre est sur la carte.
 */
function liveAlert(kind: unknown): object {
  switch (kind) {
    case "ready":
      return { alert: { title: { "loc-key": "LIVE_READY_TITLE" }, body: { "loc-key": "LIVE_READY_BODY" }, sound: "default" } };
    case "failed":
      return { alert: { title: { "loc-key": "LIVE_FAILED_TITLE" }, body: { "loc-key": "LIVE_FAILED_BODY" }, sound: "default" } };
  }
  return {};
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

// L'adresse d'envoi contient tout ce que le relais doit savoir de l'appareil,
// fermé par une clé qu'il est seul à avoir. Il n'a donc rien à garder.

import { type Bytes, fromBase64, toBase64Url } from "./bytes.ts";

export interface Device {
  /** Le jeton APNs, tel qu'Apple l'a donné à l'app. */
  token: Bytes;
  /** La clé publique (VAPID) du seul serveur qui a le droit d'écrire. */
  server: Bytes;
  /** Choisi par l'app : lui dit quel compte doit ouvrir le message. */
  subscription: Bytes;
  /** Vrai pour une app lancée par Xcode : Apple a un service à part. */
  sandbox: boolean;
  /** Vrai quand le jeton est celui d'une activité en direct, pas de l'app. */
  live: boolean;
}

/** Les bits du second octet. */
const SANDBOX = 1;
const LIVE = 2;

export const SERVER_KEY_BYTES = 65;
export const SUBSCRIPTION_BYTES = 16;
/** Apple dit de ne pas supposer 32 : la taille du jeton peut changer. */
export const MAX_TOKEN_BYTES = 128;

const VERSION = 1;
const NONCE_BYTES = 12;
const HEADER_BYTES = 2;
const FIXED_BYTES = HEADER_BYTES + SERVER_KEY_BYTES + SUBSCRIPTION_BYTES;

export async function sealKey(secret: string): Promise<CryptoKey> {
  const raw = fromBase64(secret);
  if (raw?.length !== 32) throw new Error("SEAL_KEY must be 32 bytes in base64");
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
}

export async function seal(key: CryptoKey, device: Device): Promise<string> {
  const plain = new Uint8Array(FIXED_BYTES + device.token.length);
  plain.set([VERSION, (device.sandbox ? SANDBOX : 0) | (device.live ? LIVE : 0)]);
  plain.set(device.server, HEADER_BYTES);
  plain.set(device.subscription, HEADER_BYTES + SERVER_KEY_BYTES);
  plain.set(device.token, FIXED_BYTES);
  const nonce = crypto.getRandomValues(new Uint8Array(NONCE_BYTES));
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, plain));
  const out = new Uint8Array(NONCE_BYTES + sealed.length);
  out.set(nonce);
  out.set(sealed, NONCE_BYTES);
  return toBase64Url(out);
}

/** Null pour une adresse que ce relais n'a pas donnée. */
export async function unseal(key: CryptoKey, text: string): Promise<Device | null> {
  const raw = fromBase64(text);
  if (!raw || raw.length <= NONCE_BYTES) return null;
  let plain: Bytes;
  try {
    plain = new Uint8Array(
      await crypto.subtle.decrypt({ name: "AES-GCM", iv: raw.slice(0, NONCE_BYTES) }, key, raw.slice(NONCE_BYTES)),
    );
  } catch {
    // Retouchée, ou fermée par une clé d'avant.
    return null;
  }
  if (plain[0] !== VERSION || plain.length <= FIXED_BYTES) return null;
  return {
    sandbox: (plain[1]! & SANDBOX) !== 0,
    live: (plain[1]! & LIVE) !== 0,
    server: plain.slice(HEADER_BYTES, HEADER_BYTES + SERVER_KEY_BYTES),
    subscription: plain.slice(HEADER_BYTES + SERVER_KEY_BYTES, FIXED_BYTES),
    token: plain.slice(FIXED_BYTES),
  };
}

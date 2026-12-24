// Qui envoie ? Le serveur signe chaque message avec sa clé (RFC 8292) ; seule
// celle pour laquelle l'appareil s'est abonné est admise.

import { type Bytes, fromBase64, toBase64Url, utf8 } from "./bytes.ts";

const P256 = { name: "ECDSA", namedCurve: "P-256" } as const;
const ES256 = { name: "ECDSA", hash: "SHA-256" } as const;
/** RFC 8292, 2 : un jeton ne vaut pas plus de 24 heures. */
const MAX_LIFE = 24 * 60 * 60;

/** `foreign` : un autre serveur. `invalid` : la signature ne vaut rien. */
export type Sender = "ok" | "foreign" | "invalid";

export async function checkSender(
  authorization: string | null,
  server: Bytes,
  origin: string,
  now: number,
): Promise<Sender> {
  const parameters = new Map<string, string>();
  const header = /^vapid\s+(.*)$/i.exec(authorization ?? "")?.[1];
  for (const part of header?.split(",") ?? []) {
    const [name, value] = part.trim().split(/=(.*)/s);
    if (name && value) parameters.set(name, value);
  }
  const token = parameters.get("t");
  const claimed = fromBase64(parameters.get("k") ?? "");
  if (!token || !claimed) return "invalid";
  if (toBase64Url(claimed) !== toBase64Url(server)) return "foreign";

  const [head, body, signature, extra] = token.split(".");
  if (!head || !body || !signature || extra !== undefined) return "invalid";
  const signatureBytes = fromBase64(signature);
  const claims = readJson(body);
  if (!signatureBytes || readJson(head)?.alg !== "ES256" || !claims) return "invalid";
  const expires = claims.exp;
  if (claims.aud !== origin || typeof expires !== "number") return "invalid";
  if (expires <= now || expires > now + MAX_LIFE) return "invalid";

  const key = await importServerKey(server);
  if (!key) return "invalid";
  return (await crypto.subtle.verify(ES256, key, signatureBytes, utf8(`${head}.${body}`))) ? "ok" : "invalid";
}

/** Null quand ce n'est pas un point de la courbe. */
export async function importServerKey(raw: Bytes): Promise<CryptoKey | null> {
  try {
    return await crypto.subtle.importKey("raw", raw, P256, false, ["verify"]);
  } catch {
    // La clé vient de l'app : l'appelant refuse l'abonnement.
    return null;
  }
}

function readJson(part: string): Record<string, unknown> | null {
  const raw = fromBase64(part);
  if (!raw) return null;
  try {
    const value: unknown = JSON.parse(new TextDecoder().decode(raw));
    return typeof value === "object" && value !== null ? (value as Record<string, unknown>) : null;
  } catch {
    // Vient de l'extérieur : l'appelant refuse la signature.
    return null;
  }
}

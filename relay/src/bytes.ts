// Le base64url, sans bourrage à l'écriture, avec ou sans à la lecture.

export type Bytes = Uint8Array<ArrayBuffer>;

export function toBase64(bytes: Bytes): string {
  let text = "";
  // Par morceaux : `fromCharCode` prend chaque octet en argument.
  for (let i = 0; i < bytes.length; i += 1024) {
    text += String.fromCharCode(...bytes.subarray(i, i + 1024));
  }
  return btoa(text);
}

export function toBase64Url(bytes: Bytes): string {
  return toBase64(bytes).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

/** Null quand ce n'est pas du base64. */
export function fromBase64(text: string): Bytes | null {
  try {
    const raw = atob(text.replaceAll("-", "+").replaceAll("_", "/").replace(/=+$/, ""));
    return Uint8Array.from(raw, (char) => char.charCodeAt(0));
  } catch {
    // Un texte illisible vient de l'extérieur : l'appelant le refuse.
    return null;
  }
}

export function utf8(text: string): Bytes {
  return new TextEncoder().encode(text) as Bytes;
}

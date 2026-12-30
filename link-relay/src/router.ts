// Les routes. Deux adresses mènent à la même boîte :
//
//   GET  /v1/wait/<secret>   l'écran, qui seul connaît le secret ;
//   POST /v1/boxes/<id>      le téléphone, qui a lu l'identifiant dans le QR.
//
// L'identifiant est le condensé du secret : photographier le QR permet de
// déposer, jamais d'attendre à la place de l'écran.

import { MAX_LETTER, refuse, type Bytes } from "./box.ts";
import { page } from "./page.ts";

export interface RouterOptions {
  /** Passe la requête à la boîte [id]. */
  box(id: string, request: Request): Promise<Response>;
  allow(key: string): Promise<boolean>;
}

/** Seize octets en base64url : le dernier signe n'a que quatre valeurs. */
const TOKEN = /^[A-Za-z0-9_-]{21}[AQgw]$/;

export class Router {
  readonly #options: RouterOptions;

  constructor(options: RouterOptions) {
    this.#options = options;
  }

  async handle(request: Request, caller: string): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === "/health") return new Response("ok");
    if (pathname === "/") return page(request.headers.get("accept-language") ?? "");

    const [, version, route, token, ...rest] = pathname.split("/");
    if (version !== "v1" || rest.length > 0 || !token || !TOKEN.test(token)) return refuse(404, "not_found");
    if (route === "wait") return this.#wait(request, token, caller);
    if (route === "boxes") return withCors(await this.#deposit(request, token, caller));
    return refuse(404, "not_found");
  }

  async #wait(request: Request, secret: string, caller: string): Promise<Response> {
    if (request.headers.get("upgrade")?.toLowerCase() !== "websocket") return refuse(426, "websocket_only");
    if (!(await this.#options.allow(`wait:${caller}`))) return refuse(429, "slow_down");
    // Le secret s'arrête ici : la boîte ne voit que son identifiant.
    return this.#options.box(await boxId(secret), new Request("https://box/", { headers: { upgrade: "websocket" } }));
  }

  async #deposit(request: Request, id: string, caller: string): Promise<Response> {
    // L'app web d'un téléphone demande d'abord si elle a le droit.
    if (request.method === "OPTIONS") return new Response(null, { status: 204 });
    if (request.method !== "POST") return refuse(405, "post_only");
    if (Number(request.headers.get("content-length") ?? 0) > MAX_LETTER) return refuse(413, "too_long");
    if (!(await this.#options.allow(`post:${caller}`))) return refuse(429, "slow_down");
    const body = await request.arrayBuffer();
    return this.#options.box(id, new Request("https://box/", { method: "POST", body }));
  }
}

/** Les seize premiers octets du SHA-256 du secret, tel qu'il est écrit. */
export async function boxId(secret: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret)));
  return toBase64Url(digest.slice(0, 16));
}

function toBase64Url(bytes: Bytes): string {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

/** Rien n'est lié à un compte ni à un cookie : toute origine peut déposer. */
function withCors(response: Response): Response {
  const headers = new Headers(response.headers);
  headers.set("access-control-allow-origin", "*");
  headers.set("access-control-allow-headers", "content-type");
  headers.set("access-control-allow-methods", "POST");
  headers.set("access-control-max-age", "86400");
  return new Response(response.body, { status: response.status, headers });
}

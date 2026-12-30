// L'entrée Cloudflare : les services du Worker, rien d'autre.

import { DurableObject } from "cloudflare:workers";

import { Box, refuse, type BoxStore, type Bytes, type Letter, type Waiter } from "./box.ts";
import { Router } from "./router.ts";

interface Env {
  BOXES: DurableObjectNamespace<LinkBox>;
  LIMITER: RateLimit;
}

const LETTER = "letter";

/**
 * Un Durable Object par boîte, et non Workers KV : KV peut mettre une minute à
 * montrer une valeur neuve, et retient aussi longtemps qu'elle n'existe pas.
 *
 * Les connexions passent par l'API d'hibernation : un écran qui attend toute la
 * nuit ne coûte pas de temps de calcul.
 */
export class LinkBox extends DurableObject<Env> {
  readonly #box: Box;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.#box = new Box(storeIn(ctx.storage), () => Date.now());
    // Répond sans réveiller la boîte. Ces signes de vie évitent qu'une
    // connexion muette soit coupée en route.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  override async fetch(request: Request): Promise<Response> {
    if (request.method === "POST") {
      return this.#box.deposit(new Uint8Array(await request.arrayBuffer()), this.#waiters());
    }
    if (request.headers.get("upgrade") !== "websocket") return refuse(426, "websocket_only");
    const { 0: client, 1: server } = new WebSocketPair();
    this.ctx.acceptWebSocket(server);
    await this.#box.join(waiterOn(server));
    return new Response(null, { status: 101, webSocket: client });
  }

  override async webSocketMessage(_socket: WebSocket, message: string | ArrayBuffer): Promise<void> {
    await this.#box.message(message, this.#waiters());
  }

  /** L'échéance du message : la boîte ne garde plus rien. */
  override async alarm(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }

  #waiters(): Waiter[] {
    return this.ctx.getWebSockets().map(waiterOn);
  }
}

function waiterOn(socket: WebSocket): Waiter {
  return {
    send: (body: Bytes) => socket.send(body),
    close: (code, reason) => socket.close(code, reason),
  };
}

function storeIn(storage: DurableObjectStorage): BoxStore {
  return {
    get: () => storage.get<Letter>(LETTER),
    put: async (letter) => {
      await storage.put(LETTER, letter);
      await storage.setAlarm(letter.until);
    },
    clear: async () => {
      await storage.deleteAlarm();
      await storage.deleteAll();
    },
  };
}

export default {
  async fetch(request, env): Promise<Response> {
    const router = new Router({
      box: (id, inner) => env.BOXES.get(env.BOXES.idFromName(id)).fetch(inner),
      allow: async (key) => (await env.LIMITER.limit({ key })).success,
    });
    try {
      return await router.handle(request, request.headers.get("cf-connecting-ip") ?? "unknown");
    } catch (error) {
      // Le quota gratuit du jour atteint se voit ici : l'app dit que le service
      // est indisponible, et le réseau local continue de marcher.
      console.error(error instanceof Error ? error.message : "unknown error");
      return refuse(503, "unavailable");
    }
  },
} satisfies ExportedHandler<Env>;

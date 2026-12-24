// L'entrée Cloudflare : les réglages et les services du Worker, rien d'autre.

import { Relay } from "./relay.ts";

interface Env {
  APNS_KEY: string;
  APNS_KEY_ID: string;
  APNS_TEAM_ID: string;
  APNS_TOPIC: string;
  SEAL_KEY: string;
  TOKENS: KVNamespace;
  LIMITER: RateLimit;
}

const TOKEN = "apns-token";
let relay: Relay | null = null;

function relayFor(env: Env): Relay {
  return (relay ??= new Relay({
    apple: { key: env.APNS_KEY, keyId: env.APNS_KEY_ID, teamId: env.APNS_TEAM_ID, topic: env.APNS_TOPIC },
    sealKey: env.SEAL_KEY,
    tokens: {
      get: () => env.TOKENS.get(TOKEN),
      put: (token, seconds) => env.TOKENS.put(TOKEN, token, { expirationTtl: seconds }),
    },
    allow: async (key) => (await env.LIMITER.limit({ key })).success,
    fetch: (request) => fetch(request),
    now: () => Math.floor(Date.now() / 1000),
    log: (message) => console.error(message),
  }));
}

export default {
  async fetch(request, env): Promise<Response> {
    try {
      return await relayFor(env).handle(request, request.headers.get("cf-connecting-ip") ?? "unknown");
    } catch (error) {
      // Un secret absent ou illisible. 503 : les serveurs réessaient et ne
      // désabonnent personne.
      console.error(error instanceof Error ? error.message : "unknown error");
      return Response.json({ error: "relay_unavailable" }, { status: 503 });
    }
  },
} satisfies ExportedHandler<Env>;

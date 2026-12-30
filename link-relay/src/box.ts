// Une boîte : un écran y attend, un téléphone y dépose un message chiffré.
//
// La boîte ne sait ni lire ce qu'elle garde, ni qui l'a déposé. Elle ne garde
// qu'un message, cinq minutes au plus, et l'oublie dès que l'écran l'a reçu.

/** Au-delà, ce n'est pas une adresse de serveur et une session. */
export const MAX_LETTER = 8 * 1024;

/** Le temps qu'un écran dont la connexion a sauté revienne chercher le message. */
export const LETTER_TTL_MS = 5 * 60 * 1000;

/** Ce que l'écran répond une fois le message ouvert. */
export const RECEIVED = "ok";

export type Bytes = Uint8Array<ArrayBuffer>;
export type Letter = { body: Bytes; until: number };

export interface BoxStore {
  get(): Promise<Letter | undefined>;
  /** Garde le message et demande un réveil à son échéance. */
  put(letter: Letter): Promise<void>;
  clear(): Promise<void>;
}

/** Un écran qui attend. */
export interface Waiter {
  send(body: Bytes): void;
  close(code: number, reason: string): void;
}

export class Box {
  readonly #store: BoxStore;
  readonly #now: () => number;

  constructor(store: BoxStore, now: () => number) {
    this.#store = store;
    this.#now = now;
  }

  /**
   * Le premier message déposé est le seul. Le même, renvoyé par un téléphone
   * qui n'a pas reçu la réponse, est accepté : il est déjà là.
   */
  async deposit(body: Bytes, waiters: Waiter[]): Promise<Response> {
    if (body.length === 0) return refuse(400, "empty");
    if (body.length > MAX_LETTER) return refuse(413, "too_long");

    const held = await this.#held();
    if (held && !same(held.body, body)) return refuse(409, "already_used");
    if (!held) await this.#store.put({ body, until: this.#now() + LETTER_TTL_MS });

    // Gardé même quand un écran écoute : sa connexion a pu mourir sans que
    // personne ne le sache. Il n'est effacé que sur sa réponse.
    return Response.json({ waiting: deliver(waiters, body) > 0 });
  }

  /** Un écran arrive, peut-être après le message. */
  async join(waiter: Waiter): Promise<void> {
    const held = await this.#held();
    if (held) deliver([waiter], held.body);
  }

  async message(text: string | ArrayBuffer, waiters: Waiter[]): Promise<void> {
    if (text !== RECEIVED) return;
    await this.#store.clear();
    for (const waiter of waiters) hangUp(waiter);
  }

  async #held(): Promise<Letter | undefined> {
    const letter = await this.#store.get();
    return letter && letter.until > this.#now() ? letter : undefined;
  }
}

export function refuse(status: number, error: string): Response {
  return Response.json({ error }, { status });
}

function deliver(waiters: Waiter[], body: Bytes): number {
  let reached = 0;
  for (const waiter of waiters) {
    try {
      waiter.send(body);
      reached++;
    } catch {
      // Une connexion déjà fermée : le message reste pour le retour de l'écran.
    }
  }
  return reached;
}

function hangUp(waiter: Waiter): void {
  try {
    waiter.close(1000, "done");
  } catch {
    // L'écran a raccroché le premier.
  }
}

function same(a: Bytes, b: Bytes): boolean {
  return a.length === b.length && a.every((byte, i) => byte === b[i]);
}

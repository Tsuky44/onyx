#!/usr/bin/env node
// Crée (ou réutilise) les webhooks Discord des salons de versions et les
// synchronise vers les secrets et variables GitHub Actions via `gh`.
//
// Les URLs de webhooks restent en mémoire et ne sont jamais affichées.
//
//   node scripts/discord/sync-webhooks.mjs

import { spawnSync } from 'node:child_process';

import { api, bare, findGuild } from './api.mjs';

const TARGETS = [
  { channel: 'versions', webhook: 'Onyx Releases', secret: 'DISCORD_WEBHOOK_RELEASES' },
  { channel: 'versions-bêta', webhook: 'Onyx Bêta', secret: 'DISCORD_WEBHOOK_BETA' },
];

const ROLE_VARS = [
  { role: 'Notif versions', variable: 'DISCORD_RELEASE_ROLE_ID' },
  { role: 'Notif bêta', variable: 'DISCORD_BETA_ROLE_ID' },
];

function gh(args, input) {
  const res = spawnSync('gh', args, {
    input,
    encoding: 'utf8',
    stdio: [input !== undefined ? 'pipe' : 'inherit', 'pipe', 'pipe'],
  });
  if (res.status !== 0) {
    throw new Error(`gh ${args.join(' ')} a échoué : ${res.stderr?.trim() || res.stdout?.trim()}`);
  }
}

async function ensureWebhook(channelId, name) {
  const existing = await api('GET', `/channels/${channelId}/webhooks`);
  const found = existing.find((w) => w.name === name && w.token);
  const hook = found ?? await api('POST', `/channels/${channelId}/webhooks`, { name });
  if (!hook.token) throw new Error(`Webhook ${name} sans jeton : impossible à utiliser depuis GitHub Actions.`);
  return `https://discord.com/api/webhooks/${hook.id}/${hook.token}`;
}

async function main() {
  const guild = await findGuild();
  const [channels, roles] = await Promise.all([
    api('GET', `/guilds/${guild.id}/channels`),
    api('GET', `/guilds/${guild.id}/roles`),
  ]);

  for (const target of TARGETS) {
    const channel = channels.find((c) => [0, 5].includes(c.type) && bare(c.name) === bare(target.channel));
    if (!channel) throw new Error(`Salon introuvable : ${target.channel} (lance provision.mjs d'abord).`);
    process.stdout.write(`- webhook ${target.channel} -> secret ${target.secret}… `);
    const url = await ensureWebhook(channel.id, target.webhook);
    gh(['secret', 'set', target.secret], url);
    console.log('ok');
  }

  for (const item of ROLE_VARS) {
    const role = roles.find((r) => !r.managed && bare(r.name) === bare(item.role));
    if (!role) throw new Error(`Rôle introuvable : ${item.role} (lance provision.mjs d'abord).`);
    process.stdout.write(`- rôle ${item.role} -> variable ${item.variable}… `);
    gh(['variable', 'set', item.variable, '--body', role.id]);
    console.log('ok');
  }
}

main().catch((err) => {
  console.error(`\n${err.message}`);
  process.exitCode = 1;
});

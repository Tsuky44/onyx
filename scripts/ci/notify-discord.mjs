#!/usr/bin/env node
// Envoie une notification de sortie (officielle ou bêta) vers un webhook Discord.
// Utilisé par .github/workflows/release.yml et .github/workflows/server.yml.
//
// Toute la configuration passe par l'environnement pour éviter toute injection
// shell. L'URL du webhook n'est jamais écrite dans les logs.

const webhookUrl = (process.env.DISCORD_WEBHOOK_URL ?? '').trim();
if (!webhookUrl) {
  console.log('DISCORD_WEBHOOK_URL absent — notification Discord ignorée.');
  process.exit(0);
}

const channel = (process.env.RELEASE_CHANNEL ?? '').trim();
if (channel !== 'release' && channel !== 'beta') {
  console.log(`Canal '${channel}' non notifié.`);
  process.exit(0);
}

const kind = (process.env.RELEASE_KIND ?? 'full').trim();
const version = (process.env.RELEASE_VERSION ?? '').trim();
const releaseUrl = (process.env.RELEASE_URL ?? '').trim();
const image = (process.env.DOCKER_IMAGE ?? '').trim();
const dockerTag = (process.env.DOCKER_TAG ?? '').trim();
const extraTags = (process.env.DOCKER_EXTRA_TAGS ?? '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
const roleId = (process.env.DISCORD_ROLE_ID ?? '').trim();

let platforms = [];
try {
  const parsed = JSON.parse(process.env.PLATFORMS || '[]');
  if (Array.isArray(parsed)) platforms = parsed;
} catch {
  // Ignore malformed platform list.
}

const isBeta = channel === 'beta';
const color = isBeta ? 0xc9a7f5 : 0xadc6ff;

const title = kind === 'server'
  ? (isBeta ? `🧪 Onyx Server (Bêta) — Docker :${dockerTag}` : `🐳 Onyx Server — Docker :${dockerTag}`)
  : (isBeta ? `🧪 Onyx v${version} (Bêta)` : `🚀 Onyx v${version}`);

const description = kind === 'server'
  ? (isBeta
      ? 'Nouvelle image Docker serveur bêta publiée.\n*New beta server Docker image published.*'
      : 'Nouvelle image Docker serveur publiée.\n*New server Docker image published.*')
  : (isBeta
      ? 'Une nouvelle version **bêta** est disponible pour test.\n*A new **beta** build is available for testing.*'
      : 'Une nouvelle **release officielle** d’Onyx est disponible !\n*A new **official** Onyx release is out!*');

const fields = [];
if (image && dockerTag) {
  const lines = [`\`\`\`bash\ndocker pull ${image}:${dockerTag}\n\`\`\``];
  if (extraTags.length > 0) {
    lines.push(`Tags : ${extraTags.map((t) => `\`${t}\``).join(', ')}`);
  }
  fields.push({ name: '🐳 Docker', value: lines.join('\n') });
}

if (kind === 'full') {
  const label = platforms.length > 0 ? platforms.join(', ') : 'Serveur & Web uniquement / Server & Web only';
  fields.push({ name: '📦 Plateformes / Platforms', value: label, inline: true });
}

if (releaseUrl) {
  fields.push({
    name: '🔗 Liens / Links',
    value: kind === 'server' ? `[Voir le run GitHub](${releaseUrl})` : `[Notes & téléchargements / Release notes](${releaseUrl})`,
    inline: true,
  });
}

const payload = {
  ...(roleId ? { content: `<@&${roleId}>`, allowed_mentions: { roles: [roleId] } } : {}),
  embeds: [{
    color,
    title,
    ...(releaseUrl ? { url: releaseUrl } : {}),
    description,
    fields,
    timestamp: new Date().toISOString(),
  }],
};

const res = await fetch(`${webhookUrl}?wait=true`, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify(payload),
  signal: AbortSignal.timeout(10000),
});

if (!res.ok) {
  const body = await res.text().catch(() => '');
  throw new Error(`Échec notification Discord (HTTP ${res.status}) : ${body.slice(0, 300)}`);
}

console.log(`Notification Discord envoyée (${channel}/${kind} : ${version || dockerTag}).`);

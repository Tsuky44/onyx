#!/usr/bin/env python3
"""Construit le site public GitHub Pages d'Onyx (vitrine + textes legaux).

Google Play et l'App Store exigent une URL publique pour la politique de
confidentialite (ADR-0046). Les textes restent ecrits une seule fois, dans
app/assets/legal/, ou l'app les lit hors ligne : ce script en produit la
version web, et genere une page d'accueil vitrine sur index.html qui lie
tous les documents legaux en pied de page.

Usage : python3 scripts/ci/build-legal-site.py <dossier de sortie>
"""

import html
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]

# Fichier source -> page publiee. Le nom de la page fait partie de l'URL
# declaree dans les consoles des magasins : le changer casse la fiche.
PAGES = {
    "app/assets/legal/confidentialite.txt": ("confidentialite.html", "fr"),
    "app/assets/legal/conditions.txt": ("conditions.html", "fr"),
    "docs/legal/suppression-compte.txt": ("suppression-compte.html", "fr"),
    "app/assets/legal/confidentialite.en.txt": ("privacy.html", "en"),
    "app/assets/legal/conditions.en.txt": ("terms.html", "en"),
    "docs/legal/suppression-compte.en.txt": ("account-deletion.html", "en"),
}

SITE_ASSETS = (
    ".github/assets/ui-showcase.png",
    ".github/assets/architecture.svg",
    ".github/assets/social-preview.png",
    "brand/onyx-icon.svg",
)

DATE_PREFIXES = ("Dernière mise à jour", "Last updated")
URL = re.compile(r"https?://[^\s)]+[^\s).,;]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+")

LEGAL_STYLE = """
:root { color-scheme: dark; }
body {
  margin: 0; background: #0a0a0a; color: #f5f5f7;
  font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
}
main { max-width: 720px; margin: 0 auto; padding: 48px 16px 64px; }
.back { display: inline-block; margin-bottom: 24px; color: #a1a1a6; text-decoration: none; font-size: 14px; }
.back:hover { color: #f5f5f7; }
h1 { font-size: 28px; line-height: 1.25; margin: 0 0 8px; }
h2 { font-size: 19px; margin: 32px 0 8px; }
p { margin: 0 0 12px; color: #c4c2c0; }
.date { color: #8f8d8b; font-size: 15px; }
a { color: #f5f5f7; }
"""


def inline(text: str) -> str:
    """Echappe une ligne et rend ses adresses web et e-mail cliquables."""
    out, last = [], 0
    for match in URL.finditer(text):
        out.append(html.escape(text[last:match.start()]))
        url = html.escape(match.group())
        href = url if url.startswith("http") else f"mailto:{url}"
        out.append(f'<a href="{href}">{url}</a>')
        last = match.end()
    out.append(html.escape(text[last:]))
    return "".join(out)


def render(source: str) -> tuple[str, str]:
    """Transforme un texte legal en (titre, corps HTML)."""
    lines = [line.strip() for line in source.splitlines()]
    title = lines[0]
    if not title:
        raise ValueError("la premiere ligne doit etre le titre du document")
    body = []
    for i, line in enumerate(lines[1:], start=1):
        if not line:
            continue
        following = lines[i + 1] if i + 1 < len(lines) else ""
        if line.startswith(DATE_PREFIXES):
            body.append(f'<p class="date">{inline(line)}</p>')
        elif following and not line.endswith((".", ":", ";", "?", "!")):
            body.append(f"<h2>{inline(line)}</h2>")
        else:
            body.append(f"<p>{inline(line)}</p>")
    return title, "\n".join(body)


def legal_page(title: str, body: str, lang: str = "fr") -> str:
    back_label = "← Back to Onyx" if lang == "en" else "← Retour sur Onyx"
    return f"""<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)} — Onyx</title>
<link rel="icon" type="image/svg+xml" href="assets/onyx-icon.svg">
<style>{LEGAL_STYLE}</style>
</head>
<body>
<main>
<a class="back" href="./">{back_label}</a>
<h1>{html.escape(title)}</h1>
{body}
</main>
</body>
</html>
"""


def landing_page(legal_links_html: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Onyx — Your private cinema, self-hosted</title>
<meta name="description" content="A self-hosted Go + SQLite media server and native Flutter client. Direct Play first, lighter on your server than Plex and Jellyfin.">
<meta property="og:title" content="Onyx — Your private cinema, self-hosted">
<meta property="og:description" content="Direct Play first, single-binary Go + SQLite server, native app for Desktop, Mobile & TV.">
<meta property="og:image" content="https://tsuky44.github.io/onyx/assets/social-preview.png">
<meta property="og:type" content="website">
<link rel="icon" type="image/svg+xml" href="assets/onyx-icon.svg">
<style>
:root {{
  color-scheme: dark;
  --bg: #0a0a0a;
  --surface: #141414;
  --surface-2: #1c1c1e;
  --border: rgba(255, 255, 255, 0.09);
  --text: #f5f5f7;
  --muted: #a1a1a6;
  --accent: #0a84ff;
  --ice: #adc6ff;
}}
* {{ box-sizing: border-box; }}
html, body {{
  margin: 0;
  background: var(--bg);
  color: var(--text);
  font: 16px/1.6 system-ui, -apple-system, "Segoe UI", Inter, Roboto, sans-serif;
  -webkit-font-smoothing: antialiased;
}}
a {{ color: inherit; }}
.wrap {{ max-width: 1080px; margin: 0 auto; padding: 0 24px; }}
header {{
  position: sticky; top: 0; z-index: 10;
  background: rgba(10, 10, 10, 0.78);
  backdrop-filter: blur(20px);
  border-bottom: 1px solid var(--border);
}}
.nav {{
  height: 64px;
  display: flex; align-items: center; justify-content: space-between; gap: 16px;
}}
.brand {{
  display: inline-flex; align-items: center; gap: 10px;
  text-decoration: none; font-weight: 700; letter-spacing: 0.16em; font-size: 14px;
}}
.brand img {{ width: 28px; height: 28px; }}
.nav-links {{ display: flex; align-items: center; gap: 20px; font-size: 14px; color: var(--muted); }}
.nav-links a {{ text-decoration: none; }}
.nav-links a:hover {{ color: var(--text); }}
.hero {{ padding: 72px 0 40px; text-align: center; }}
.pill {{
  display: inline-block; padding: 5px 12px; border-radius: 999px;
  font-size: 12px; font-weight: 600; letter-spacing: 0.08em; text-transform: uppercase;
  color: var(--ice); background: rgba(173, 198, 255, 0.10); border: 1px solid rgba(173, 198, 255, 0.28);
  margin-bottom: 20px;
}}
h1 {{
  margin: 0 auto 16px; max-width: 760px;
  font-size: clamp(32px, 5vw, 52px); line-height: 1.08; letter-spacing: -0.03em; font-weight: 650;
}}
.lead {{
  margin: 0 auto 30px; max-width: 640px;
  font-size: 18px; color: var(--muted);
}}
.cta {{ display: flex; flex-wrap: wrap; justify-content: center; gap: 12px; margin-bottom: 44px; }}
.btn {{
  display: inline-flex; align-items: center; justify-content: center;
  height: 44px; padding: 0 22px; border-radius: 12px;
  font-size: 14.5px; font-weight: 600; text-decoration: none;
  border: 1px solid var(--border); background: var(--surface);
  transition: transform .15s ease, background .15s ease;
}}
.btn:hover {{ background: var(--surface-2); transform: translateY(-1px); }}
.btn.primary {{ background: var(--text); color: #0a0a0a; border-color: transparent; }}
.btn.primary:hover {{ background: #ffffff; }}
.btn.discord {{ background: #5865f2; color: #ffffff; border-color: transparent; }}
.btn.discord:hover {{ background: #4752c4; }}
.showcase {{
  width: 100%; border-radius: 16px; display: block;
  border: 1px solid var(--border);
  box-shadow: 0 30px 80px rgba(0, 0, 0, 0.7);
}}
section {{ padding: 56px 0; border-top: 1px solid var(--border); }}
h2 {{ margin: 0 0 12px; font-size: 26px; letter-spacing: -0.02em; }}
.section-sub {{ margin: 0 0 28px; color: var(--muted); max-width: 680px; }}
.grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(230px, 1fr)); gap: 16px; }}
.card {{
  background: var(--surface); border: 1px solid var(--border);
  border-radius: 14px; padding: 22px;
}}
.card h3 {{ margin: 0 0 8px; font-size: 16.5px; }}
.card p {{ margin: 0; font-size: 14.5px; color: var(--muted); }}
pre {{
  margin: 0; padding: 18px 20px; border-radius: 12px; overflow-x: auto;
  background: var(--surface); border: 1px solid var(--border);
  font: 14px/1.6 ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
  color: #e8e6e4;
}}
.arch {{ width: 100%; border-radius: 14px; display: block; border: 1px solid var(--border); }}
footer {{
  border-top: 1px solid var(--border);
  padding: 40px 0 56px; color: var(--muted); font-size: 14px;
}}
.legal-links {{ display: flex; flex-wrap: wrap; gap: 14px 22px; margin: 16px 0; }}
.legal-links a {{ color: var(--muted); text-decoration: none; }}
.legal-links a:hover {{ color: var(--text); }}
@media (max-width: 640px) {{
  .nav-links {{ display: none; }}
  .hero {{ padding-top: 44px; }}
}}
</style>
</head>
<body>
<header>
  <div class="wrap nav">
    <a class="brand" href="./">
      <img src="assets/onyx-icon.svg" alt="Onyx">
      <span>ONYX</span>
    </a>
    <nav class="nav-links">
      <a href="#why">Why Onyx</a>
      <a href="#requests">Requests</a>
      <a href="#install">Quick Start</a>
      <a href="https://github.com/Tsuky44/onyx">GitHub</a>
      <a href="https://discord.gg/27e498duuy">Discord</a>
    </nav>
  </div>
</header>

<main class="wrap">
  <div class="hero">
    <span class="pill">Public Beta · Self-Hosted</span>
    <h1>Your private cinema. Fast, quiet, self-hosted.</h1>
    <p class="lead">
      A single-binary Go &amp; SQLite media server with a unified Flutter client.
      Direct Play first, and noticeably lighter on your server than Plex and Jellyfin.
    </p>
    <div class="cta">
      <a class="btn primary" href="https://github.com/Tsuky44/onyx">View on GitHub</a>
      <a class="btn discord" href="https://discord.gg/27e498duuy">Join Discord</a>
      <a class="btn" href="https://github.com/Tsuky44/onyx/releases">Downloads</a>
    </div>
    <img class="showcase" src="assets/ui-showcase.png" alt="Onyx desktop and video player interface">
  </div>

  <section id="why">
    <h2>Built to stay out of the way</h2>
    <p class="section-sub">Your files, your server, your accounts — no cloud login and no telemetry.</p>
    <div class="grid">
      <div class="card">
        <h3>Lighter on your server</h3>
        <p>One Go binary and SQLite in a single Docker container — no heavy runtime and no external database to maintain, compared to Plex or Jellyfin.</p>
      </div>
      <div class="card">
        <h3>Direct Play first</h3>
        <p>Native engines per platform (mpv, ExoPlayer, AetherEngine) stream files untouched over HTTP Range. Hardware transcoding only steps in when needed.</p>
      </div>
      <div class="card">
        <h3>All your screens</h3>
        <p>Available on the App Store (iOS, iPadOS, Apple TV), macOS (.dmg), Windows, Web, LG webOS, and Android (direct APK or closed Google Play beta).</p>
      </div>
      <div class="card">
        <h3>Private &amp; invite-only</h3>
        <p>Share with family and friends using invite links, permissions, QR code TV pairing, synced resume progress, and Watch Together.</p>
      </div>
    </div>
  </section>

  <section>
    <h2>How Onyx streams</h2>
    <p class="section-sub">Every playback picks the lightest path your device can decode natively.</p>
    <img class="arch" src="assets/architecture.svg" alt="Onyx architecture and playback pipeline">
  </section>

  <section id="requests">
    <h2>Built-in Media Requests</h2>
    <p class="section-sub">
      Optionally enable an integrated Requests tab inside Onyx so invited users can discover and request missing movies or shows.
    </p>
    <div class="grid">
      <div class="card">
        <h3>Jellyseerr &amp; Overseerr</h3>
        <p>Connect your existing Jellyseerr (Jellyfin/Emby ecosystem) or Overseerr instance with its URL and API key directly from the setup wizard.</p>
      </div>
      <div class="card">
        <h3>MediaHub (Private Testing)</h3>
        <p>A dedicated companion service built to pair tightly with Onyx with live progress and import notifications. Ask for access on the <a href="https://discord.gg/27e498duuy">Onyx Discord</a>.</p>
      </div>
      <div class="card">
        <h3>Android Closed Beta</h3>
        <p>Looking for Android testers ahead of the Google Play Store release! Join the <a href="https://discord.gg/27e498duuy">Discord</a> to request access, or grab the APK directly.</p>
      </div>
    </div>
  </section>

  <section id="install">
    <h2>Quick Start with Docker</h2>
    <p class="section-sub">Download <code>docker-compose.yml</code> from GitHub, point <code>./media</code> to your library, and start the server:</p>
    <pre>docker compose up -d</pre>
    <p style="margin-top: 14px; color: var(--muted); font-size: 14.5px;">
      Then open <code>http://&lt;your-server&gt;:8080</code> to create the owner account and complete the guided setup wizard.
    </p>
  </section>
</main>

<footer>
  <div class="wrap">
    <div>© 2026 Tsuky · Source-available under the <a href="https://github.com/Tsuky44/onyx/blob/master/LICENSE">PolyForm Noncommercial 1.0.0</a> license.</div>
    <div class="legal-links">
      {legal_links_html}
    </div>
    <div style="font-size: 12.5px; color: #6e6e73;">
      Onyx does not provide, host, or sell any media content. This product uses the TMDB API but is not endorsed or certified by TMDB.
    </div>
  </div>
</footer>
</body>
</html>
"""


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit("usage : build-legal-site.py <dossier de sortie>")
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)

    assets_dir = out / "assets"
    assets_dir.mkdir(parents=True, exist_ok=True)
    for rel in SITE_ASSETS:
        src = ROOT / rel
        if src.is_file():
            shutil.copy2(src, assets_dir / src.name)

    links = []
    for source, (target, lang) in PAGES.items():
        title, body = render((ROOT / source).read_text(encoding="utf-8"))
        (out / target).write_text(legal_page(title, body, lang), encoding="utf-8")
        links.append(f'<a href="{target}">{html.escape(title)}</a>')

    (out / "index.html").write_text(
        landing_page("\n      ".join(links)), encoding="utf-8"
    )
    # Sans ce fichier, GitHub Pages passe le site dans Jekyll, inutile ici.
    (out / ".nojekyll").write_text("", encoding="utf-8")


if __name__ == "__main__":
    main()

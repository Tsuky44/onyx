<div align="center">

<picture>
  <img src=".github/assets/hero-banner.svg" alt="Onyx — Your private cinema" width="100%" />
</picture>

<br/>

[![Discord](https://img.shields.io/badge/Discord-Join%20Community-5865F2?style=flat-square&logo=discord&logoColor=white)](https://discord.gg/27e498duuy)
[![Latest Release](https://img.shields.io/github/v/release/Tsuky44/onyx?style=flat-square&label=Release&color=adc6ff)](https://github.com/Tsuky44/onyx/releases)
[![Server: Go](https://img.shields.io/badge/Server-Go%20%2B%20SQLite-00ADD8?style=flat-square&logo=go&logoColor=white)](#how-it-works)
[![Client: Flutter](https://img.shields.io/badge/Client-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)](#platforms)
[![Docker](https://img.shields.io/badge/Deploy-Docker-2496ED?style=flat-square&logo=docker&logoColor=white)](#quick-start)
[![License](https://img.shields.io/badge/License-PolyForm%20Noncommercial-3a3f45?style=flat-square)](LICENSE)

<p>
  <strong>English</strong> · <a href="README.fr.md">Français</a>
</p>

<p>
  <a href="#why-onyx">Why Onyx</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#media-requests">Requests</a> ·
  <a href="#platforms">Platforms</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#community--feedback">Discord &amp; Feedback</a> ·
  <a href="#license">License</a>
</p>

</div>

---

**Onyx** is a self-hosted media server and its native client app, built to watch your personal movie and TV library across your screens with minimal overhead.

<div align="center">
  <img src=".github/assets/ui-showcase.png" alt="Onyx desktop and video player interface" width="100%" />
</div>

## Why Onyx

- **Lighter on your server than Plex and Jellyfin** — The server is a single Go binary backed by SQLite, with no heavy runtime and no external database to maintain. It stays quiet on a home server, mini-PC, or NAS.
- **Direct Play first** — Files are streamed untouched over HTTP Range and decoded natively by each device (`mpv` on Windows, `ExoPlayer` on Android, `AetherEngine` on Apple platforms). Remuxing or hardware transcoding only kicks in when a device cannot decode the file.
- **One cohesive app across screens** — Desktop, mobile, TV, and web share the same design language, synchronized resume state, and native input (mouse/keyboard, touch, or TV remote).
- **Private by default** — No cloud account, no telemetry, no mandatory third-party service. Your files, your server, your accounts.

---

## How It Works

<div align="center">
  <img src=".github/assets/architecture.svg" alt="Onyx architecture and playback pipeline" width="100%" />
</div>

1. **Index your folders** — Point Onyx to your movie and TV directories during the first-run wizard. It probes streams with `ffprobe`, fetches posters and metadata from TMDB, and watches folders for new files automatically.
2. **Connect your devices** — The first account becomes the owner; family and friends join by invitation. TVs pair by scanning a QR code from your phone.
3. **Play cleanly** — The client reports its native codec support and the server picks the cheapest path: **Direct Play**, **Remux** (copying video untouched), or **Hardware HLS Transcoding** (NVENC, Quick Sync, VA-API, VideoToolbox).

---

## Core Capabilities

- **Playback**: Direct Play priority, hardware-accelerated fallback transcoding, HDR/Dolby Vision handling, remembered audio & subtitle tracks, intro/credits skip, and auto-next episode.
- **Library**: Automatic movie/series recognition, TMDB metadata, collections, multiple versions per title, and global search.
- **Sharing & Multi-device**: Invite-only accounts with permissions, synced playback progress across devices, Watch Together, and offline downloads.
- **Admin**: Guided first-run setup wizard, live playback activity, optional 2FA/HTTPS, and built-in client app distribution from the server itself.

---

## Media Requests

Onyx includes an optional **Requests** tab directly inside the app (desktop, mobile, and TV) so invited users can browse trending titles, search for missing movies or shows, and track when they become available — without leaving Onyx. The tab stays hidden unless you connect a request service.

- **Jellyseerr & Overseerr** — Connect your existing **Jellyseerr** (Jellyfin/Emby ecosystem) or **Overseerr** instance with its URL and API key right from the setup wizard or server settings. Onyx automatically maps requests to matching user accounts.
- **MediaHub *(testing phase)*** — **MediaHub** is a companion media-management and request service built specifically to pair tightly with Onyx, adding live progress tracking and instant import notifications inside the app. MediaHub is currently in **private testing** — if you'd like to try it, [ask for access on the Onyx Discord](https://discord.gg/27e498duuy).

---

## Platforms

| Platform | Engine | Availability |
|---|---|---|
| **Windows** | mpv | ✅ Installer & portable ZIP (with auto-update) |
| **macOS** | AetherEngine | ✅ Available as `.dmg` |
| **Android & Android TV** | ExoPlayer | ✅ Direct APK · 🧪 Closed Google Play beta |
| **iOS & iPadOS** | AetherEngine | ✅ Available on the App Store |
| **Apple TV (tvOS)** | AetherEngine | ✅ Available on the App Store |
| **Web** | Browser | ✅ Available (served directly by the server) |
| **LG TV (webOS 6+)** | Web launcher | 🧪 Experimental ([setup guide](docs/webos.md)) |

> **Looking for Android testers:** Onyx is currently in closed testing ahead of its Google Play Store release. If you'd like to help test it through Google Play, [join the Discord](https://discord.gg/27e498duuy) and ask to join the closed beta — otherwise the APK is available directly from your server or [GitHub Releases](https://github.com/Tsuky44/onyx/releases).

---

## Quick Start

### 1. Start the server (Docker Compose)

Prerequisites: Docker and Docker Compose.

1. Download [`docker-compose.yml`](docker-compose.yml).
2. Replace `./media` with the path to your media folder.
3. Start the container:

```bash
docker compose up -d
```

4. Open `http://<your-server>:8080` and create the first account (owner). The setup wizard walks you through libraries and your TMDB API key.

> **Installing remotely?** When creating the owner account from outside your local network, the wizard asks for a one-time setup code printed in the server logs: `docker logs onyx-server`.

For NVIDIA GPU transcoding, Intel/AMD `/dev/dri`, `PUID`/`PGID`, HTTPS, and reverse proxy settings, see [`server/README.md`](server/README.md).

### 2. Install the client app

Once your server is running, download the matching app directly from **Settings → Applications**, or grab the latest installers from [GitHub Releases](https://github.com/Tsuky44/onyx/releases).

> **Beta installers note:** Desktop builds are not yet signed with paid Apple/Windows store certificates. On macOS, if Gatekeeper blocks the app, run `xattr -cr /Applications/Onyx.app`. On Windows, click **More info → Run anyway** in SmartScreen.

---

## Community & Feedback

Onyx is currently in **beta**, and real-world testing feedback is the best way to shape it.

- **Discord**: [Join the Onyx Discord server](https://discord.gg/27e498duuy) for help, testing feedback, and release updates.
- **Bug reports & playback issues**: Open an issue on [GitHub Issues](https://github.com/Tsuky44/onyx/issues) using the templates.
- **Ideas & Q&A**: Start a thread in [GitHub Discussions](https://github.com/Tsuky44/onyx/discussions).

---

## Contributing

Bug reports, ideas, and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a PR (contributions require accepting the [CLA](CLA.md)).

### Repository Layout

| Directory | Purpose |
|---|---|
| [`server/`](server/) | Go backend: REST API, indexer, streaming, transcoding |
| [`app/`](app/) | Cross-platform Flutter client |
| [`contract/`](contract/) | Shared API contract verified by both server and client |
| [`brand/`](brand/) | Logos, icons, and visual identity |
| [`docs/`](docs/) | Guides and Architecture Decision Records ([`docs/adr/`](docs/adr/)) |

---

## License

**© 2026 Tsuky.** Onyx is **source-available** under the [PolyForm Noncommercial License 1.0.0](LICENSE).

Personal and non-commercial use is completely free: you can read the code, self-host Onyx for yourself, your family, and your friends, modify it, and share it. Commercial use (reselling, paid hosting, or bundling in a commercial product) requires a written license. The **Onyx** name and logo are not covered by the license; modified distributions must use a different name and branding.

# Stage 1: Build the Go binary
#
# Le compilateur tourne sur la machine qui construit (BUILDPLATFORM) et vise
# l'architecture de l'image (TARGETARCH) : Go compile en croisé, donc l'image
# arm64 ne coûte pas une compilation émulée.
FROM --platform=$BUILDPLATFORM golang:1.27-alpine AS builder

ARG TARGETARCH
# La version annoncée sur /api/ping. Voir buildinfo.
ARG VERSION=dev
# Le canal de l'image (server.yml) : un serveur de test propose aussi les
# préversions de l'app. Vide ailleurs. Voir buildinfo.Channel.
ARG CHANNEL=

WORKDIR /app

# Copy dependency definition and checksums
COPY go.mod go.sum ./

# Download dependencies (will use Docker cache unless go.mod or go.sum change!)
RUN go mod download

# Copy all source files
COPY . .

# Build a statically-linked binary (pure Go, CGO disabled) for the image's
# architecture — amd64 unless the build asks for another platform.
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH:-amd64} go build \
    -ldflags="-w -s -X project-player/server/buildinfo.Version=${VERSION} -X project-player/server/buildinfo.Channel=${CHANNEL}" -o media-server .

# --- Image amd64 : Ubuntu et le FFmpeg de BtbN -------------------------------
#
# Le FFmpeg d'Alpine n'a ni NVENC ni NVDEC (pas de ffnvcodec dans son
# APKBUILD), et les bibliothèques que le NVIDIA Container Toolkit injecte
# (libcuda, libnvidia-encode) sont compilées pour la glibc : musl ne les charge
# pas. L'image amd64 tourne donc sur Ubuntu, avec le FFmpeg 8.1 de BtbN, la
# même branche que celui d'Alpine 3.24, construit avec NVENC, NVDEC, VAAPI,
# QSV, libplacebo et Vulkan. C'est l'image de tous les tags pour amd64 : une
# carte NVIDIA n'a plus d'image à part, il lui suffit de `runtime: nvidia`.
# Voir docs/adr/2026-11-27-fytroz-image-nvidia.md et
# docs/adr/2026-12-08-fytroz-nvidia-dans-l-image-de-tout-le-monde.md.
#
# La dernière étape du fichier choisit selon TARGETARCH : cette image pour
# amd64, l'image Alpine pour arm64. Seules les étapes de l'architecture visée
# se construisent.
FROM --platform=$BUILDPLATFORM alpine:3.24 AS ffmpeg-nvidia
# `latest` de la branche 8.1 : les correctifs de la 8.1 seulement, jamais une
# 9.0. BtbN ne garde pas ses constructions datées assez longtemps pour les
# épingler (14 jours, ou la dernière du mois).
#
# gpl-shared : ffmpeg et ffprobe partagent leurs libav*, là où la construction
# statique les embarque deux fois (175 Mo chacun).
ARG FFMPEG_NVIDIA_URL=https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-n8.1-latest-linux64-gpl-shared-8.1.tar.xz
ADD ${FFMPEG_NVIDIA_URL} /tmp/ffmpeg.tar.xz
# /out est ce qui part sous /usr/local : les deux binaires et les
# bibliothèques versionnées, sans ffplay ni les liens de développement.
#
# xz décompresse, pas `tar -J` : le tar de BusyBox a son propre décodeur xz,
# qui refuse cette archive (« tar: corrupted data ») même avec le paquet xz
# installé.
RUN apk --no-cache add xz \
    && mkdir -p /ffmpeg /out/bin /out/lib \
    && xz -d /tmp/ffmpeg.tar.xz \
    && tar -xf /tmp/ffmpeg.tar -C /ffmpeg --strip-components=1 \
    && cp /ffmpeg/bin/ffmpeg /ffmpeg/bin/ffprobe /out/bin/ \
    && cp -P /ffmpeg/lib/*.so.* /out/lib/

FROM ubuntu:24.04 AS runtime-amd64
# gosu tient le rôle de su-exec (docker-entrypoint.sh prend celui qu'il
# trouve). mesa-vulkan-drivers apporte lavapipe, le Vulkan logiciel du Dolby
# Vision profil 5 (ADR-0060), et le Vulkan des circuits Intel et AMD ; wget
# sert la sonde de santé.
#
# Les pilotes VAAPI, pour qu'un Intel ou un AMD passé par /dev/dri garde ce
# que l'image Alpine lui donnait (ADR-0023) : intel-media-va-driver-non-free
# sert les Intel GEN8 et plus (5e génération), dans la construction qui garde
# les noyaux non libres d'Intel ; i965-va-driver ceux d'avant ; mesa-va-drivers
# les AMD. Chargés seulement par un FFmpeg qui ouvre le périphérique.
#
# libva et libdrm ne servent pas la carte NVIDIA, mais ce FFmpeg les ouvre à
# la demande et s'arrête net (abort) quand elles manquent : `-hwaccel auto`
# essaie VAAPI dès que CUDA ne répond pas, donc sur toute session d'un hôte où
# la carte n'est pas visible. Présentes, l'essai échoue et le décodage reste
# logiciel, comme sur l'image Alpine.
#
# libegl1 : le pilote Vulkan de NVIDIA (libGLX_nvidia, que le Toolkit monte)
# charge libEGL.so.1 à la demande. Sans elle il refuse de s'initialiser
# (« Could not get 'vkCreateInstance' via 'vk_icdGetInstanceProcAddr' »), la
# carte n'apparaît pas dans Vulkan et libplacebo garde le rendu logiciel. Vu
# sur une P2200, pilote 580, le 2026-11-27.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
         ca-certificates tzdata wget gosu \
         libvulkan1 mesa-vulkan-drivers libegl1 \
         libva2 libva-drm2 libva-x11-2 libdrm2 \
         intel-media-va-driver-non-free i965-va-driver mesa-va-drivers \
    && rm -rf /var/lib/apt/lists/*
COPY --from=ffmpeg-nvidia /out/ /usr/local/
RUN ldconfig

WORKDIR /app
COPY --from=builder /app/media-server .
RUN mkdir -p /app/data /app/downloads
COPY docker-entrypoint.sh /app/docker-entrypoint.sh
RUN sed -i 's/\r$//' /app/docker-entrypoint.sh && chmod +x /app/docker-entrypoint.sh

# Lus par le NVIDIA Container Toolkit quand le conteneur tourne avec
# `runtime: nvidia` (sur Unraid : --runtime=nvidia et le plugin Nvidia-Driver) :
# toutes les cartes, et les bibliothèques que FFmpeg ouvre (CUDA, NVENC/NVDEC,
# nvidia-smi). `graphics` ajoute le Vulkan de la carte : le serveur l'essaie
# au démarrage contre le Vulkan logiciel pour le tone mapping d'un Dolby
# Vision profil 5, et garde le plus rapide (streaming/vulkan_device.go). Le
# compose ou le modèle Unraid peut viser une carte par son UUID. Sans
# `runtime: nvidia`, le Toolkit ne lit rien et ces variables ne font rien.
#
# Pas de VIDEO_ENCODER : sans lui, le profil matériel essaie chaque encodeur
# dont le périphérique est passé au conteneur et le planificateur choisit
# (ADR 2026-11-25-tsuky-profil-materiel-et-planificateur). `auto`, que cette
# image réglait quand elle était à part, forcerait un seul encodeur pour tous.
ENV NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,video,utility,graphics

EXPOSE 8080
# Les mêmes que l'image Alpine plus bas : les garder en phase.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3     CMD if [ -n "$TLS_CERT_FILE" ]; then           wget -q --no-check-certificate -O /dev/null https://127.0.0.1:8080/api/ping;         else           wget -q -O /dev/null http://127.0.0.1:8080/api/ping;         fi || exit 1
ENV MOVIES_DIR=/media/Films \
    SERIES_DIR=/media/Series
ENTRYPOINT ["/app/docker-entrypoint.sh", "-port", "8080", "-db", "/app/data/player.db"]

# --- Image arm64 : Alpine ---------------------------------------------------
#
# L'étape ffmpeg-nvidia prend la construction linux64 (amd64) de BtbN : arm64
# (NAS ARM, Raspberry Pi) garde Alpine et son FFmpeg, comme avant.
#
# Épinglée : `latest` changeait de version d'Alpine — et donc de FFmpeg — sans
# que rien ne change ici. Monter de version doit être un changement voulu.
FROM alpine:3.24 AS runtime-arm64

# Install basic dependencies (ca-certificates, tzdata, ffmpeg)
# su-exec : quitter root au démarrage quand PUID est réglé (docker-entrypoint.sh).
#
# mesa-vulkan-swrast : le Vulkan logiciel dont le filtre libplacebo de FFmpeg a
# besoin pour appliquer la couche RPU d'un Dolby Vision profil 5 sur un hôte
# sans GPU (ADR-0060). Il pèse ~240 Mo — LLVM — et ne se charge que dans le
# FFmpeg d'une telle session.
RUN apk --no-cache add ca-certificates tzdata ffmpeg su-exec mesa-vulkan-swrast

# Les pilotes VAAPI : sans eux, FFmpeg ne voit pas le circuit vidéo d'un
# processeur Intel ou AMD même quand /dev/dri est passé au conteneur, et tout
# le décodage comme tout l'encodage restent sur les cœurs (ADR-0023).
# intel-media-driver sert les Intel depuis la 5e génération, libva-intel-driver
# ceux d'avant, mesa-va-gallium les AMD. Les deux premiers n'existent que pour
# x86_64. ~47 Mo, chargés seulement par un FFmpeg qui ouvre le périphérique.
#
# mesa-vulkan-intel : le Vulkan du même circuit, pour que le tone mapping d'un
# Dolby Vision profil 5 (libplacebo) tourne sur lui plutôt que sur le Vulkan
# logiciel, qui tient tous les cœurs sans atteindre le temps réel sur un 4K
# (voir streaming/vulkan_device.go). Sans /dev/dri, il ne trouve aucun
# périphérique et le serveur garde le rendu logiciel.
RUN apk --no-cache add mesa-va-gallium \
    && if [ "$(apk --print-arch)" = "x86_64" ]; then \
         apk --no-cache add intel-media-driver libva-intel-driver mesa-vulkan-intel; \
       fi

WORKDIR /app

# Copy the compiled binary from the builder stage
COPY --from=builder /app/media-server .

# Create the data directory (where the database lives). /app/downloads starts
# empty: the installers are no longer baked into the image but fetched from the
# GitHub Release of the server's version (ADR-0062). The folder stays for an
# installer the admin uploads by hand, which wins over the Release.
RUN mkdir -p /app/data /app/downloads

# Le `sed` retire les fins de ligne Windows : l'image se construit aussi depuis
# un poste Windows (publish-image.ps1), où le script arrive en CRLF et ne
# trouverait plus son interpréteur (« /bin/sh^M »).
COPY docker-entrypoint.sh /app/docker-entrypoint.sh
RUN sed -i 's/\r$//' /app/docker-entrypoint.sh && chmod +x /app/docker-entrypoint.sh

# Default port
EXPOSE 8080

# /api/ping ne touche ni la base ni le disque des médias : il dit seulement que
# le processus répond. Le démarrage laisse le temps d'ouvrir la base.
# Avec TLS_CERT_FILE, le serveur ne parle plus que HTTPS : la sonde suit, sans
# vérifier un certificat émis pour un autre nom que 127.0.0.1.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3     CMD if [ -n "$TLS_CERT_FILE" ]; then           wget -q --no-check-certificate -O /dev/null https://127.0.0.1:8080/api/ping;         else           wget -q -O /dev/null http://127.0.0.1:8080/api/ping;         fi || exit 1

# Configure default paths inside container
ENV MOVIES_DIR=/media/Films \
    SERIES_DIR=/media/Series

# Run the media server with database pointing to the persistent volume
ENTRYPOINT ["/app/docker-entrypoint.sh", "-port", "8080", "-db", "/app/data/player.db"]

# --- L'image publiée --------------------------------------------------------
#
# Un seul tag pour toutes les machines : BuildKit (buildx, Docker 23 et plus)
# fixe TARGETARCH pour chaque plateforme, et seule l'étape de celle-ci se
# construit. Une autre architecture que amd64 et arm64 n'a pas d'étape et
# échoue ici.
FROM runtime-${TARGETARCH} AS runtime

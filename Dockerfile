# syntax=docker/dockerfile:1
#
# Marveen — Docker image for Synology (DS1522+ / x86_64, glibc)
# -------------------------------------------------------------
# A Marveen natív modult (better-sqlite3) és a Claude Agent SDK saját
# `claude` binárisát használja. Mindkettő glibc/x86_64-re épül, ezért a
# Debian (bookworm) alapkép a helyes választás — NEM Alpine (musl), mert
# azon az SDK a rossz natív variánst választaná ("ld-musl-* not found").
#
# Kétlépcsős build: a builder lefordítja a TypeScriptet és lefordítja a
# natív modult; a runtime kép csak a futáshoz szükséges csomagokat kapja.

# ---------------------------------------------------------------------------
# 1) Builder — TS fordítás + natív modulok (better-sqlite3, SDK subpackage-ek)
# ---------------------------------------------------------------------------
FROM node:22-bookworm-slim AS builder

# node-gyp toolchain a better-sqlite3-hoz (ha nincs prebuilt binári).
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 make g++ git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Előbb csak a manifest → jobb build cache. npm ci a natív modulokat is
# glibc/x64-re fordítja, és telepíti az SDK linux-x64 (glibc) subpackage-ét.
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

# Forrás + TypeScript build → dist/
COPY . .
RUN npm run build

# ---------------------------------------------------------------------------
# 2) Runtime — futtató kép
# ---------------------------------------------------------------------------
FROM node:22-bookworm-slim AS runtime

# Futásidejű bináris függőségek, amiket a Marveen a PATH-on vár:
#   git      – claude/mcp műveletek
#   tmux     – az agent panelek (channel plugin) tmux munkameneteket használnak
#   procps   – ps: az app argv alapján egyeztet folyamatokat (process-lock)
#   lsof     – portfoglaltság ellenőrzés
#   curl     – health / letöltések
#   python3  – az entrypoint seedeli vele a ~/.claude configot
#   unzip    – plugin/segéd letöltésekhez
# (ffmpeg-et NEM teszünk be — csak hangüzenetekhez kell; kis kép a cél.)
RUN apt-get update && apt-get install -y --no-install-recommends \
      git tmux procps lsof curl ca-certificates python3 unzip \
    && rm -rf /var/lib/apt/lists/*

# bun — a Telegram channel plugin natív pollere ezt indítja. (Ha nem
# használsz Telegram csatornát, nem árt, hogy jelen van.)
ENV BUN_INSTALL=/usr/local/bun
ENV PATH="/usr/local/bun/bin:${PATH}"
RUN curl -fsSL https://bun.sh/install | bash \
    && ln -sf /usr/local/bun/bin/bun /usr/local/bin/bun

# Standalone Claude Code CLI (`claude`) a PATH-ra. Az agent-hívások az SDK
# beágyazott binárisát használják, de a channel plugin és a `claude mcp list`
# a globális CLI-t várja.
RUN npm install -g @anthropic-ai/claude-code --no-audit --no-fund \
    && claude --version || true

WORKDIR /app

# A kész alkalmazás a builderből (node_modules a natív buildekkel + dist +
# a runtime-ban is olvasott adatfájlok: templates/, seed-*/, skills/, stb.).
COPY --from=builder /app ./

# Entrypoint: idempotens first-run seed (a ~/.claude onboarding megkerülése,
# CLAUDE.md/SOUL.md generálás), majd `node dist/index.js`.
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# A dashboard konténeren belül minden interfészen figyeljen, hogy a Synology
# host portmappelni tudja. (A .env-ben is állítsd WEB_HOST=0.0.0.0-ra —
# a config a fájlból olvas; ez itt csak a process.env-es fallback kedvéért van.)
ENV WEB_HOST=0.0.0.0 \
    WEB_PORT=3420 \
    MARVEEN_ENV=linux-server \
    NODE_ENV=production

EXPOSE 3420

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["node", "dist/index.js"]

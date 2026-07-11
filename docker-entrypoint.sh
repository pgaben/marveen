#!/usr/bin/env bash
# Marveen konténer entrypoint.
#
# Idempotens first-run seed, ami az install-linux.sh runtime-kritikus
# lépéseit reprodukálja NEM-interaktívan, hogy a konténer tisztán induljon:
#   1. store/ könyvtár (SQLite DB helye)
#   2. ~/.claude váz + onboarding wizard "kész" jelölés (különben a
#      headless claude a témaválasztón megáll)
#   3. ~/.claude/settings.json — skipDangerousModePermissionPrompt
#   4. CLAUDE.md / SOUL.md generálása template-ből (ha hiányzik)
# Minden lépés kihagyható, ha a fájl már létezik (mount-olt volume-ból jön).
set -euo pipefail

APP_DIR="${APP_DIR:-/app}"
HOME_DIR="${HOME:-/root}"

log() { printf '[entrypoint] %s\n' "$*"; }

# --- .env sanity ----------------------------------------------------------
# A Marveen a config-ot a /app/.env FÁJLBÓL olvassa (readEnvFile), NEM a
# process.env-ből. Ha nincs mount-olva, figyelmeztetünk, de nem állunk le —
# hátha csak dashboardot néz valaki.
if [ ! -f "${APP_DIR}/.env" ]; then
  log "FIGYELEM: nincs ${APP_DIR}/.env — a bot tokenek/OWNER_NAME/WEB_HOST üresek lesznek."
  log "         Mount-old be a .env fájlt:  - ./.env:/app/.env:ro"
fi

# --- 1) store/ ------------------------------------------------------------
mkdir -p "${APP_DIR}/store"

# --- 2) ~/.claude váz -----------------------------------------------------
mkdir -p "${HOME_DIR}/.claude/channels" \
         "${HOME_DIR}/.claude/skills" \
         "${HOME_DIR}/.claude/scheduled-tasks"
chmod 700 "${HOME_DIR}/.claude" 2>/dev/null || true

# --- 3) onboarding + settings seed (csak ha hiányzik) ---------------------
python3 - "$HOME_DIR" <<'PYEOF'
import json, os, sys, pathlib
home = sys.argv[1]

# ~/.claude.json — onboarding kész, hogy a headless claude ne álljon meg
p = pathlib.Path(home) / ".claude.json"
data = {}
if p.exists():
    try: data = json.loads(p.read_text())
    except Exception: data = {}
changed = False
if not data.get("hasCompletedOnboarding"):
    data["hasCompletedOnboarding"] = True; changed = True
if not data.get("theme"):
    data["theme"] = "dark"; changed = True
if changed:
    p.write_text(json.dumps(data, indent=2))
    try: os.chmod(p, 0o600)
    except Exception: pass

# ~/.claude/settings.json — a dangerous-mode prompt előre elfogadva
s = pathlib.Path(home) / ".claude" / "settings.json"
sdata = {}
if s.exists():
    try: sdata = json.loads(s.read_text())
    except Exception: sdata = {}
if not sdata.get("skipDangerousModePermissionPrompt"):
    sdata["skipDangerousModePermissionPrompt"] = True
    s.write_text(json.dumps(sdata, indent=2))
    try: os.chmod(s, 0o600)
    except Exception: pass
PYEOF

# --- 4) CLAUDE.md / SOUL.md a template-ből (ha hiányzik) ------------------
# Egy kulcs értékét olvassa ki a .env-ből, a körülvevő idézőjeleket levágva.
env_val() {
  [ -f "${APP_DIR}/.env" ] || return 0
  sed -n "s/^$1=//p" "${APP_DIR}/.env" | head -1 | sed -e 's/^["'"'"']//' -e 's/["'"'"']$//'
}
OWNER_NAME_VAL="$(env_val OWNER_NAME || true)"
BOT_NAME_VAL="$(env_val BOT_NAME || true)"
MAIN_AGENT_ID_VAL="$(env_val MAIN_AGENT_ID || true)"
CHAT_ID_VAL="$(env_val ALLOWED_CHAT_ID || true)"
: "${OWNER_NAME_VAL:=Owner}"
: "${BOT_NAME_VAL:=Marveen}"
: "${MAIN_AGENT_ID_VAL:=marveen}"

if [ ! -f "${APP_DIR}/CLAUDE.md" ] && [ -f "${APP_DIR}/templates/CLAUDE.md.template" ]; then
  sed -e "s/{{OWNER_NAME}}/${OWNER_NAME_VAL}/g" \
      -e "s|{{INSTALL_DIR}}|${APP_DIR}|g" \
      -e "s/{{CHAT_ID}}/${CHAT_ID_VAL}/g" \
      -e "s/{{BOT_NAME}}/${BOT_NAME_VAL}/g" \
      -e "s/{{MAIN_AGENT_ID}}/${MAIN_AGENT_ID_VAL}/g" \
      "${APP_DIR}/templates/CLAUDE.md.template" > "${APP_DIR}/CLAUDE.md" || true
  log "CLAUDE.md generálva"
fi

if [ ! -f "${APP_DIR}/SOUL.md" ] && [ -f "${APP_DIR}/templates/SOUL.md.template" ]; then
  sed -e "s/{{OWNER_NAME}}/${OWNER_NAME_VAL}/g" \
      -e "s/{{BOT_NAME}}/${BOT_NAME_VAL}/g" \
      "${APP_DIR}/templates/SOUL.md.template" > "${APP_DIR}/SOUL.md" || true
  log "SOUL.md generálva"
fi

# --- Auth állapot infó ----------------------------------------------------
if [ -f "${HOME_DIR}/.claude/.credentials.json" ] || [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  log "Claude auth: OK (credentials vagy ANTHROPIC_API_KEY jelen van)"
else
  log "FIGYELEM: nincs Claude hitelesítés. Vagy adj meg ANTHROPIC_API_KEY-t,"
  log "         vagy jelentkezz be egyszer:  docker exec -it marveen claude"
fi

log "Indulás: $*"
exec "$@"

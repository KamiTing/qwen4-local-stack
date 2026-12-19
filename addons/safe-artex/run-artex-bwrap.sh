#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STACK_DIR="${STACK_DATA_DIR:-$HOME/.local/share/qwen4-local-stack}"
RUNTIME_DIR="${ARTEX_RUNTIME_DIR:-$STACK_DIR/artex-runtime}"
DATA_DIR="${ARTEX_DATA_DIR:-$STACK_DIR/artex-data}"
BROWSER_DIR="${ARTEX_BROWSER_DIR:-$STACK_DIR/artex-browser}"
JUICESHOP_DIR="${ARTEX_JUICESHOP_DIR:-$STACK_DIR/artex-juiceshop/app}"

UI_PORT="${ARTEX_UI_PORT:-8787}"
BASALT_PORT="${ARTEX_BASALT_PORT:-11441}"
EGRESS_PORT="${ARTEX_EGRESS_PORT:-8899}"
EGRESS_MODE="${ARTEX_EGRESS_MODE:-off}"
LLM_MODEL="${ARTEX_LLM_MODEL:-qwen4-mtp:128k}"
CTX_K="${ARTEX_CTX_K:-128}"

NODE_DIR=""
for cand in "${ARTEX_NODE_DIR:-}" "$STACK_DIR/runtime/node" "$HOME/.local/pi-runtime/node"; do
  if [ -n "$cand" ] && [ -x "$cand/bin/node" ]; then
    NODE_DIR="$cand"
    break
  fi
done
if [ -z "$NODE_DIR" ]; then
  echo "[x] WSL Node.js 22+ not found. Run install.ps1 first." >&2
  exit 1
fi
NODE_BIN="$NODE_DIR/bin/node"

if [ ! -x "$RUNTIME_DIR/artex" ]; then
  echo "[x] Missing $RUNTIME_DIR/artex. Build it first with addons/safe-artex/build-artex.sh" >&2
  exit 1
fi
if [ -z "${WIN_PIPE_SCRIPT:-}" ]; then
  echo "[x] WIN_PIPE_SCRIPT is required (points to core/agent/win-tcp-pipe.cjs on Windows)" >&2
  exit 1
fi

mkdir -p "$DATA_DIR"
# Keep read-only copies of config and inner bridge on Linux ext4 (zero /mnt/* exposure inside bwrap)
cp "$SCRIPT_DIR/config.json" "$RUNTIME_DIR/config.json"
cp "$SCRIPT_DIR/artex-inner-bridge.mjs" "$RUNTIME_DIR/artex-inner-bridge.mjs"
chmod 0644 "$RUNTIME_DIR/config.json" "$RUNTIME_DIR/artex-inner-bridge.mjs"

# Generate 48-char random JWT signing key outside /artex/data and expose read-only at /opt/artex/jwt.key
if [ ! -s "$RUNTIME_DIR/jwt.key" ]; then
  python3 -c 'import secrets, string; print("".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(48)), end="")' > "$RUNTIME_DIR/jwt.key"
  chmod 0600 "$RUNTIME_DIR/jwt.key"
fi

# Seed default skills into isolated writable data dir on first run
if [ ! -d "$DATA_DIR/skills" ] && [ -d "$RUNTIME_DIR/skills" ]; then
  cp -a "$RUNTIME_DIR/skills" "$DATA_DIR/skills"
fi

# Seed default local Qwen4 profiles, isolated browser MCP, and workers=1 whenever DB exists
if [ -f "$DATA_DIR/artex.sqlite" ]; then
  ARTEX_BASALT_PORT="$BASALT_PORT" \
  ARTEX_LLM_MODEL="$LLM_MODEL" \
  ARTEX_CTX_K="$CTX_K" \
  ARTEX_EGRESS_MODE="$EGRESS_MODE" \
  ARTEX_EGRESS_PORT="$EGRESS_PORT" \
  ARTEX_BROWSER_DIR="$BROWSER_DIR" \
    python3 "$SCRIPT_DIR/seed-profile.py" "$DATA_DIR/artex.sqlite" || true
fi

BRIDGE_DIR="$(mktemp -d /tmp/artex-bridge-XXXXXX)"
chmod 0700 "$BRIDGE_DIR"

HOST_BRIDGE_PID=""
cleanup() {
  if [ -n "$HOST_BRIDGE_PID" ]; then
    kill "$HOST_BRIDGE_PID" 2>/dev/null || true
    wait "$HOST_BRIDGE_PID" 2>/dev/null || true
  fi
  rm -rf "$BRIDGE_DIR"
}
trap cleanup EXIT INT TERM

ARTEX_BRIDGE_DIR="$BRIDGE_DIR" \
ARTEX_UI_PORT="$UI_PORT" \
ARTEX_BASALT_PORT="$BASALT_PORT" \
ARTEX_EGRESS_MODE="$EGRESS_MODE" \
  "$NODE_BIN" "$SCRIPT_DIR/artex-host-bridge.mjs" &
HOST_BRIDGE_PID=$!

for _ in $(seq 1 40); do
  if [ "$EGRESS_MODE" = "ssrf-proxy" ]; then
    [ -S "$BRIDGE_DIR/basalt.sock" ] && [ -S "$BRIDGE_DIR/egress.sock" ] && break
  else
    [ -S "$BRIDGE_DIR/basalt.sock" ] && break
  fi
  sleep 0.1
done
if [ ! -S "$BRIDGE_DIR/basalt.sock" ]; then
  echo "[x] Host bridge failed to create basalt.sock" >&2
  exit 1
fi
if [ "$EGRESS_MODE" = "ssrf-proxy" ] && [ ! -S "$BRIDGE_DIR/egress.sock" ]; then
  echo "[x] Host bridge failed to create egress.sock" >&2
  exit 1
fi

CHROME_INNER=""
if [ -d "$BROWSER_DIR/browsers" ]; then
  CHROME_REL="$(cd "$BROWSER_DIR/browsers" && find . -maxdepth 3 -type f -name 'chrome' | head -n 1 | sed 's|^\./||')"
  [ -n "$CHROME_REL" ] && CHROME_INNER="/opt/artex-browser/browsers/$CHROME_REL"
fi

BWRAP_ARGS=(
  --unshare-all
  --die-with-parent
  --new-session
  --clearenv
  --setenv PATH "/opt/node/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  --setenv HOME "/artex/home"
  --setenv TMPDIR "/tmp"
  --setenv TERM "xterm-256color"
  --setenv XDG_CONFIG_HOME "/artex/home/.config"
  --setenv XDG_CACHE_HOME "/artex/home/.cache"
  --setenv PLAYWRIGHT_BROWSERS_PATH "/opt/artex-browser/browsers"
  --setenv ARTEX_CONFIG "/opt/artex/config.json"
  --setenv ARTEX_DB_PATH "/artex/data/artex.sqlite"
  --setenv ARTEX_SKILL_DIR "/artex/data/skills"
  --setenv ARTEX_UI_PORT "$UI_PORT"
  --setenv ARTEX_BASALT_PORT "$BASALT_PORT"
  --setenv ARTEX_EGRESS_MODE "$EGRESS_MODE"
  --setenv ARTEX_EGRESS_PORT "$EGRESS_PORT"
  --setenv ARTEX_LLM_PROVIDER "openai"
  --setenv ARTEX_LLM_MODEL "$LLM_MODEL"
  --setenv ARTEX_LLM_BASE_URL "http://127.0.0.1:${BASALT_PORT}/v1"
  --setenv OPENAI_API_KEY "local-backend"
  --setenv ARTEX_LLM_STREAM "true"
  --ro-bind /usr /usr
  --ro-bind /etc/ssl /etc/ssl
  --ro-bind /etc/ca-certificates /etc/ca-certificates
  --ro-bind /etc/hosts /etc/hosts
  --ro-bind /etc/passwd /etc/passwd
  --ro-bind /etc/group /etc/group
  --ro-bind /etc/nsswitch.conf /etc/nsswitch.conf
  --proc /proc
  --dev /dev
  --tmpfs /tmp
  --tmpfs /dev/shm
  --tmpfs /artex
  --dir /artex/home
  --dir /run
  --ro-bind "$RUNTIME_DIR" /opt/artex
  --ro-bind "$NODE_DIR" /opt/node
  --bind "$DATA_DIR" /artex/data
  --bind "$BRIDGE_DIR" /run/artex-bridge
  --chdir /artex/data
)

if [ -n "$CHROME_INNER" ]; then
  BWRAP_ARGS+=(--setenv CHROMIUM "$CHROME_INNER")
fi

if [ "$EGRESS_MODE" = "ssrf-proxy" ]; then
  BWRAP_ARGS+=(
    --setenv HTTP_PROXY "http://127.0.0.1:${EGRESS_PORT}"
    --setenv HTTPS_PROXY "http://127.0.0.1:${EGRESS_PORT}"
    --setenv http_proxy "http://127.0.0.1:${EGRESS_PORT}"
    --setenv https_proxy "http://127.0.0.1:${EGRESS_PORT}"
    --setenv NO_PROXY "127.0.0.1,localhost"
    --setenv no_proxy "127.0.0.1,localhost"
  )
fi

if [ -d "$BROWSER_DIR" ]; then
  BWRAP_ARGS+=(--ro-bind "$BROWSER_DIR" /opt/artex-browser)
fi

if [ -d "$JUICESHOP_DIR" ] && [ "${ARTEX_ENABLE_JUICESHOP:-0}" = "1" ]; then
  BWRAP_ARGS+=(--bind "$JUICESHOP_DIR" /opt/juiceshop)
fi

for d in bin lib lib64 sbin; do
  if [ -L "/$d" ]; then
    BWRAP_ARGS+=(--symlink "$(readlink "/$d")" "/$d")
  elif [ -d "/$d" ]; then
    BWRAP_ARGS+=(--ro-bind "/$d" "/$d")
  fi
done

if [ "${1:-}" = "--verify" ]; then
  exec bwrap "${BWRAP_ARGS[@]}" /bin/bash -c '
    set -euo pipefail
    /opt/node/bin/node /opt/artex/artex-inner-bridge.mjs &
    BPID=$!
    trap "kill $BPID 2>/dev/null || true" EXIT
    sleep 0.3

    # 1. Verify Windows host drives are completely absent
    if [ -e /mnt/c ] || [ -e /mnt/d ] || [ -e /mnt ]; then echo "FAIL_HOST_DRIVE_VISIBLE"; exit 1; fi
    echo "PASS_HOST_DRIVES_HIDDEN"

    # 2. Verify /opt/artex and /opt/artex-browser are strictly read-only
    if touch /opt/artex/.ro_test 2>/dev/null; then echo "FAIL_OPT_WRITABLE"; exit 1; fi
    if [ -d /opt/artex-browser ] && touch /opt/artex-browser/.ro_test 2>/dev/null; then echo "FAIL_BROWSER_WRITABLE"; exit 1; fi
    echo "PASS_OPT_AND_BROWSER_READONLY"

    # 3. Verify direct raw internet is blocked (--unshare-net)
    if /opt/node/bin/node -e "
      const net = require(\"node:net\");
      const s = net.connect({host:\"1.1.1.1\", port:443, timeout:1500});
      s.on(\"connect\", () => process.exit(0));
      s.on(\"error\", () => process.exit(2));
      s.on(\"timeout\", () => process.exit(2));
    "; then
      echo "FAIL_DIRECT_NET_ALLOWED"; exit 1
    fi
    echo "PASS_DIRECT_NET_BLOCKED"

    # 4. Verify local LLM bridge (127.0.0.1:11441)
    MODELS=$(/opt/node/bin/node -e "
      fetch(\"http://127.0.0.1:\" + process.env.ARTEX_BASALT_PORT + \"/v1/models\")
        .then(r => r.json())
        .then(j => { console.log((j.data||[]).map(x=>x.id).join(\",\")); })
        .catch(e => { console.error(e); process.exit(1); });
    ")
    echo "PASS_LLM_BRIDGE=$MODELS"

    # 5. If SSRF-guarded egress proxy is enabled, verify 403 on private/loopback and 200 on public HTTPS
    if [ "${ARTEX_EGRESS_MODE:-off}" = "ssrf-proxy" ]; then
      for target in http://127.0.0.1:11445/health http://192.168.1.1/ http://169.254.169.254/latest/meta-data/; do
        CODE=$(NO_PROXY="" no_proxy="" curl -s -o /dev/null -w "%{http_code}" --proxy "http://127.0.0.1:${ARTEX_EGRESS_PORT}" --max-time 5 "$target" || true)
        if [ "$CODE" != "403" ]; then echo "FAIL_SSRF_NOT_403 $target code=$CODE"; exit 1; fi
      done
      echo "PASS_EGRESS_SSRF_BLOCKED_403"

      PUB_CODE=$(curl -s -o /dev/null -w "%{http_code}" --proxy "http://127.0.0.1:${ARTEX_EGRESS_PORT}" --max-time 10 https://example.com || true)
      if [ "$PUB_CODE" != "200" ]; then echo "FAIL_PUBLIC_HTTPS code=$PUB_CODE"; exit 1; fi
      echo "PASS_EGRESS_PUBLIC_HTTPS=200"
    fi

    # 6. Verify isolated Headless Chromium if installed
    if [ -d /opt/artex-browser ]; then
      if [ "${ARTEX_EGRESS_MODE:-off}" = "ssrf-proxy" ]; then
        TITLE=$(/opt/node/bin/node -e "
          const { chromium } = require(\"/opt/artex-browser/app/node_modules/playwright-core\");
          (async () => {
            const b = await chromium.launch({ headless: true, args: [\"--no-sandbox\"], proxy: { server: \"http://127.0.0.1:\" + process.env.ARTEX_EGRESS_PORT, bypass: \"127.0.0.1,localhost\" } });
            const p = await b.newPage();
            await p.goto(\"https://example.com\", { timeout: 15000 });
            console.log(await p.title());
            await b.close();
          })().catch(e => { console.error(e); process.exit(1); });
        ")
        echo "PASS_ISOLATED_BROWSER_HTTPS=$TITLE"
      else
        TITLE=$(/opt/node/bin/node -e "
          const { chromium } = require(\"/opt/artex-browser/app/node_modules/playwright-core\");
          (async () => {
            const b = await chromium.launch({ headless: true, args: [\"--no-sandbox\"] });
            const p = await b.newPage();
            await p.setContent(\"<html><head><title>ISOLATED-CHROMIUM-OK</title></head><body>ok</body></html>\");
            console.log(await p.title());
            await b.close();
          })().catch(e => { console.error(e); process.exit(1); });
        ")
        echo "PASS_ISOLATED_BROWSER_OFFLINE=$TITLE"
      fi
    fi

    # 7. Verify ARTEX boots cleanly with embedded SQLite
    /opt/artex/artex -addr "127.0.0.1:${ARTEX_UI_PORT}" -data /artex/data -proxy 127.0.0.1:8788 > /tmp/artex.log 2>&1 &
    APID=$!
    trap "kill $APID $BPID 2>/dev/null || true" EXIT
    OK=0
    for _ in $(seq 1 40); do
      if /opt/node/bin/node -e "
        fetch(\"http://127.0.0.1:\" + process.env.ARTEX_UI_PORT + \"/api/health\")
          .then(r => process.exit(r.status === 200 ? 0 : 1))
          .catch(() => process.exit(1));
      " 2>/dev/null; then
        OK=1; break
      fi
      sleep 0.25
    done
    if [ "$OK" != "1" ]; then
      echo "FAIL_ARTEX_BOOT"
      cat /tmp/artex.log || true
      exit 1
    fi
    echo "PASS_ARTEX_BOOT_SQLITE"
    echo "ALL_ARTEX_SANDBOX_CHECKS_PASSED"
  '
fi

exec bwrap "${BWRAP_ARGS[@]}" /bin/bash -c '
  set -euo pipefail
  /opt/node/bin/node /opt/artex/artex-inner-bridge.mjs &
  BPID=$!
  JPID=""
  if [ -f /opt/juiceshop/build/app.js ]; then
    (cd /opt/juiceshop && HOST=127.0.0.1 PORT=3000 /opt/node/bin/node /opt/juiceshop/build/app.js > /tmp/juiceshop.log 2>&1) &
    JPID=$!
  fi
  trap "kill $BPID $JPID 2>/dev/null || true" EXIT
  sleep 0.25
  exec /opt/artex/artex -addr "127.0.0.1:${ARTEX_UI_PORT}" -data /artex/data -proxy 127.0.0.1:8788 "$@"
' -- "$@"

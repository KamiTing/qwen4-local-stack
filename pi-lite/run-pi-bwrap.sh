#!/usr/bin/env bash
set -euo pipefail

NODE_DIR="$HOME/.local/pi-runtime/node"
PI_DIR="$HOME/.local/pi-runtime/pi"
NODE_BIN="$NODE_DIR/bin/node"
PI_BIN="$PI_DIR/bin/pi"
LITE_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_HOST="${PI_WORKSPACE_WSL:-$(dirname "$LITE_DIR")}"
STATE_DIR="$HOME/.local/pi-lite-state"
SOCK_PATH="/tmp/pi-lite-gw-$$.sock"
LLM_SOCK="/tmp/pi-lite-llm-$$.sock"
IMG_SOCK="/tmp/pi-lite-img-$$.sock"

mkdir -p "$STATE_DIR/agent/extensions" "$STATE_DIR/tmp"
cp -f "$LITE_DIR/models.json" "$STATE_DIR/agent/models.json"
cp -f "$LITE_DIR/settings.json" "$STATE_DIR/agent/settings.json"
cp -f "$LITE_DIR/web-tools.mjs" "$STATE_DIR/agent/extensions/web-tools.mjs"

LLAMA_PORT="${LLAMA_PORT:-11441}"
IMAGE_BRIDGE_PORT="${IMAGE_BRIDGE_PORT:-11445}"
ENABLE_IMAGE_BRIDGE="${ENABLE_IMAGE_BRIDGE:-0}"

# Start per-session WSL->Windows interop Unix-socket bridges (zero fixed TCP ports in WSL)
WIN_PORT="$LLAMA_PORT" LISTEN_SOCK="$LLM_SOCK" "$NODE_BIN" "$LITE_DIR/wsl-to-win-11441.mjs" >/tmp/pi-lite-w2w-$$.log 2>&1 &
W2W_PID=$!
IMG_PID=""
if [ "$ENABLE_IMAGE_BRIDGE" = "1" ]; then
  WIN_PORT="$IMAGE_BRIDGE_PORT" LISTEN_SOCK="$IMG_SOCK" "$NODE_BIN" "$LITE_DIR/wsl-to-win-11441.mjs" >/tmp/pi-lite-img-$$.log 2>&1 &
  IMG_PID=$!
fi

# Start gateway-unix.mjs outside sandbox (has internet + localhost LLM & optional image bridge access)
UPSTREAM_HOST="${UPSTREAM_HOST:-127.0.0.1}" \
LLAMA_PORT="$LLAMA_PORT" \
IMAGE_BRIDGE_PORT="$IMAGE_BRIDGE_PORT" \
UPSTREAM_LLM_SOCK="$LLM_SOCK" \
UPSTREAM_IMG_SOCK="${IMG_PID:+$IMG_SOCK}" \
ACTIVE_MODEL="${ACTIVE_MODEL:-qwen4-mtp:128k}" \
WORKSPACE_HOST="$WORKSPACE_HOST" \
PI_GW_SOCK="$SOCK_PATH" \
  "$NODE_BIN" "$LITE_DIR/gateway-unix.mjs" >/tmp/pi-lite-gw-$$.log 2>&1 &
GW_PID=$!
trap 'kill "$GW_PID" "$W2W_PID" ${IMG_PID:+"$IMG_PID"} 2>/dev/null || true; rm -f "$SOCK_PATH" "$LLM_SOCK" "$IMG_SOCK" /tmp/pi-lite-gw-$$.log /tmp/pi-lite-w2w-$$.log /tmp/pi-lite-img-$$.log' EXIT

for _ in $(seq 1 40); do
  [ -S "$SOCK_PATH" ] && break
  sleep 0.05
done
if [ ! -S "$SOCK_PATH" ]; then
  echo "[pi-lite] gateway failed to start:" >&2
  cat /tmp/pi-lite-gw-$$.log >&2 || true
  exit 1
fi

# Determine inner command: --verify runs isolation check, otherwise launches Pi TUI
INNER_CMD='
  /opt/node/bin/node /opt/pi-lite/sock-bridge.mjs &
  BRIDGE_PID=$!
  trap "kill $BRIDGE_PID 2>/dev/null || true" EXIT
  sleep 0.15
'
if [ "${1:-}" = "--verify" ]; then
  INNER_CMD+='  /opt/node/bin/node /opt/pi-lite/verify-lite-isolation.mjs'
else
  INNER_CMD+='  mkdir -p /workspace/.pi-lite/sessions
  exec /opt/pi/bin/pi --agent-dir /home/sandbox/.pi/agent --provider llamacpp --model qwen4-mtp:128k --thinking high --offline --no-extensions -e /opt/pi-lite/web-tools.mjs --no-mcp --no-skills --no-context-files --session-dir /workspace/.pi-lite/sessions --append-system-prompt "The only host workspace mounted here is /workspace. Host paths outside /workspace are unavailable. Direct bash network access is blocked, so use web_search, web_fetch, git_clone, and generate_image when you need online or local bridge tools." "$@"'
fi

# Verify bwrap works (Ubuntu 24.04 AppArmor may block unprivileged user namespaces)
if ! bwrap --unshare-net --ro-bind / / /bin/true 2>/dev/null; then
  echo "[pi-lite] ERROR: bwrap --unshare-net failed." >&2
  echo "[pi-lite] On Ubuntu 24.04+, AppArmor may restrict unprivileged user namespaces." >&2
  echo "[pi-lite] Fix: add an AppArmor profile for /usr/bin/bwrap or run:" >&2
  echo "[pi-lite]   sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0" >&2
  exit 1
fi

# Launch Pi inside strict bwrap --unshare-net + read-only root + isolated workspace
bwrap \
  --unshare-net \
  --unshare-pid \
  --die-with-parent \
  --ro-bind /usr /usr \
  --ro-bind /bin /bin \
  --ro-bind /lib /lib \
  --ro-bind-try /lib64 /lib64 \
  --ro-bind /sbin /sbin \
  --ro-bind /etc /etc \
  --ro-bind "$NODE_DIR" /opt/node \
  --ro-bind "$PI_DIR" /opt/pi \
  --ro-bind "$LITE_DIR" /opt/pi-lite \
  --bind "$WORKSPACE_HOST" /workspace \
  --bind "$STATE_DIR/agent" /home/sandbox/.pi/agent \
  --bind "$SOCK_PATH" /run/pi-gw.sock \
  --tmpfs /tmp \
  --proc /proc \
  --dev /dev \
  --chdir /workspace \
  --clearenv \
  --setenv HOME /home/sandbox \
  --setenv PATH /opt/node/bin:/opt/pi/bin:/usr/local/bin:/usr/bin:/bin \
  --setenv LANG C.UTF-8 \
  --setenv LC_ALL C.UTF-8 \
  --setenv TERM "${TERM:-xterm-256color}" \
  --setenv PI_CODING_AGENT_DIR /home/sandbox/.pi/agent \
  --setenv PI_GATEWAY_URL http://127.0.0.1:8080 \
  --setenv PI_GW_SOCK /run/pi-gw.sock \
  --setenv ENABLE_IMAGE_BRIDGE "$ENABLE_IMAGE_BRIDGE" \
  /bin/bash -c "$INNER_CMD" -- "$@"

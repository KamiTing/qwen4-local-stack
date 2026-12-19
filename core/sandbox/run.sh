#!/usr/bin/env bash
set -euo pipefail
umask 077
ROOT=$(cd -- "$(dirname "$0")/../.." && pwd -P)
MODE=$1; shift
WS=${STACK_WORKSPACE:?}
[[ "$WS" == /mnt/?/* && "$(realpath -e -- "$WS")" == "$WS" && -f "$WS/.qwen-stack" && ! -L "$WS/.qwen-stack" ]] || { echo 'Invalid workspace. Run install.ps1.' >&2; exit 1; }
[[ "$ROOT/" != "$WS/"* && "$WS/" != "$ROOT/"* && "$(cat "$WS/.qwen-stack")" == qwen4-local-stack ]] || exit 1
APP="$HOME/.local/share/qwen4-local-stack"
export STACK_STATE="$APP/states/$(printf '%s' "$WS" | sha256sum | cut -c1-20)"
RUNTIME="$APP/runtime"
if [[ "$USE_EXISTING_RUNTIME" == 1 ]]; then RUNTIME="$HOME/.local/pi-runtime"; fi
NODE_DIR="$RUNTIME/node"; PI_DIR="$RUNTIME/pi"
NODE_BIN="$NODE_DIR/bin/node"; LITE_DIR="$ROOT/core/agent"
SKILL_TOOL="$ROOT/core/skill-history/skill_versions.py"
STATE_DIR="$STACK_STATE"
has() { [[ ",$FEATURES," == *",$1,"* ]]; }
mkdir -p "$STATE_DIR/skill-versions"
for part in .pi-lite .pi-lite/sessions .pi-lite/skills projects outputs outputs/images outputs/browser outputs/static-analysis repos repos/incoming; do
  p="$WS/$part"
  if [[ "$MODE" == install && ! -e "$p" && ! -L "$p" ]]; then mkdir -- "$p"; fi
  [[ -d "$p" && "$(realpath -e -- "$p")" == "$p" ]] || { echo "Missing or redirected: $part" >&2; exit 1; }
done
if [[ "$MODE" == history ]]; then exec python3 -I "$SKILL_TOOL" "$@"; fi
if [[ "$MODE" == install ]]; then
  if [[ "$USE_EXISTING_RUNTIME" != 1 ]]; then bash "$LITE_DIR/setup-wsl-runtime.sh"; fi
  if has static-analysis; then
    bash "$ROOT/addons/static-analysis/install-static-tools.sh"
    if [[ ! -e "$STATE_DIR/analysis-seeded" ]]; then
      seed="$WS/.pi-lite/skills/static-analysis"
      if [[ ! -e "$seed" && ! -L "$seed" ]]; then cp -R "$ROOT/skills/seeds/static-analysis" "$seed"; fi
      touch "$STATE_DIR/analysis-seeded"
    fi
  fi
  if has browser; then
    export PATH="$NODE_DIR/bin:$PATH"
    npm install --no-audit --no-fund --prefix "$APP/browser" playwright
    PLAYWRIGHT_BROWSERS_PATH="$APP/browser/browsers" "$APP/browser/node_modules/.bin/playwright" install chromium
  fi
  exit 0
fi
for exe in bwrap python3 flock "$NODE_BIN" "$PI_DIR/bin/pi" "$PI_DIR/bin/rg" "$PI_DIR/bin/fd" "$WIN_NODE_WSL"; do
  command -v "$exe" >/dev/null || { echo "Missing $exe" >&2; exit 1; }
done
export PI_BROWSER_ROOT="$APP/browser" PLAYWRIGHT_BROWSERS_PATH="$APP/browser/browsers"
if has browser; then test -x "$APP/browser/node_modules/.bin/playwright" || { echo 'Install browser first' >&2; exit 1; }; fi
if has git-clone; then command -v git >/dev/null; fi
SESSION_DIR=$(mktemp -d /tmp/stack.XXXXXXXX)
SOCK_PATH="$SESSION_DIR/gateway.sock"; LLM_SOCK="$SESSION_DIR/llm.sock"; IMG_SOCK="$SESSION_DIR/image.sock"
cleanup() {
  if [[ -n "${WATCH:-}" ]]; then
    kill -TERM "$WATCH" 2>/dev/null || true
    wait "$WATCH" || python3 -I "$SKILL_TOOL" start || echo 'Skill backup failed' >&2
  fi
  for pid in "${GW_PID:-}" "${LLM_PID:-}" "${IMG_PID:-}"; do
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
  done
  if [[ "$SESSION_DIR" == /tmp/stack.???????? && ! -L "$SESSION_DIR" ]]; then rm -rf -- "$SESSION_DIR"; fi
}
trap cleanup EXIT
touch "$SESSION_DIR/stop"
mkdir -p "$SESSION_DIR/agent/node_modules"
ln -s /opt/pi/lib/node_modules/@earendil-works "$SESSION_DIR/agent/node_modules/@earendil-works"
PREF="$STATE_DIR/display.json"
if [[ "$MODE" != chat ]]; then PREF="$SESSION_DIR/display.json"; fi
"$NODE_BIN" "$ROOT/core/sandbox/prepare-state.mjs" "$ROOT/config" "$SESSION_DIR/agent" "$PREF"
MOUNTS=(--tmpfs /workspace --bind "$WS/projects" /workspace/projects
  --bind "$WS/.pi-lite/skills" /workspace/.agents/skills
  --bind "$WS/.pi-lite/sessions" /workspace/.pi-lite/sessions
  --bind "$SESSION_DIR/stop" /workspace/.pi-lite/stop-basalt.flag
  --bind "$WS/outputs" /workspace/outputs --ro-bind "$WS/repos/incoming" /workspace/repos/incoming)
winps=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe
"$winps" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$(wslpath -w "$ROOT/core/sandbox/Discover-Roots.ps1")" -Workspace "$STACK_WINDOWS" </dev/null >"$SESSION_DIR/root-list"
while IFS= read -r -d '' mode && IFS= read -r -d '' name; do
  [[ "$mode" == bind || "$mode" == ro-bind ]] || exit 1
  [[ -n "$name" && "$name" != .* && "$name" != */* && "$(realpath -e -- "$WS/$name")" == "$WS/$name" ]] || exit 1
  MOUNTS+=("--$mode" "$WS/$name" "/workspace/$name")
done <"$SESSION_DIR/root-list"
MOUNTS+=(--remount-ro /workspace)
EXT=(-e /opt/pi-lite/checkpoint.mjs -e /opt/addons/network/tools.mjs)
if has images; then EXT+=(-e /opt/addons/terminal/toggle-images.mjs -e /opt/addons/terminal/big-image.mjs); fi
if has clipboard; then EXT+=(-e /opt/addons/terminal/paste-image.mjs); fi
if has static-analysis; then
  STATIC="$APP/static-tools"
  [[ -x "$STATIC/ghidra/support/analyzeHeadless" && -x "$STATIC/corvus/corvus" && -x "$STATIC/jdk/bin/java" ]] || { echo 'Install static tools first'; exit 1; }
  MOUNTS+=(--ro-bind "$STATIC" /opt/static-tools --bind "$WS/outputs/static-analysis" /reports)
  EXT+=(-e /opt/addons/static-analysis/static-analysis.mjs)
fi
WIN_PORT="$LLAMA_PORT" LISTEN_SOCK="$LLM_SOCK" "$NODE_BIN" "$LITE_DIR/wsl-to-win-11441.mjs" </dev/null &
LLM_PID=$!
if has image; then
  WIN_PORT="$IMAGE_BRIDGE_PORT" LISTEN_SOCK="$IMG_SOCK" "$NODE_BIN" "$LITE_DIR/wsl-to-win-11441.mjs" </dev/null &
  IMG_PID=$!
fi
UPSTREAM_LLM_SOCK="$LLM_SOCK" UPSTREAM_IMG_SOCK="$IMG_SOCK" WORKSPACE_HOST="$WS" PI_GW_SOCK="$SOCK_PATH" \
 "$NODE_BIN" "$LITE_DIR/gateway-unix.mjs" </dev/null >"$SESSION_DIR/gw.log" 2>&1 &
GW_PID=$!
for _ in {1..100}; do
  if [[ -S "$SOCK_PATH" && -S "$LLM_SOCK" && ( -z "${IMG_PID:-}" || -S "$IMG_SOCK" ) ]]; then break; fi
  sleep 0.05
done
[[ -S "$SOCK_PATH" && -S "$LLM_SOCK" && ( -z "${IMG_PID:-}" || -S "$IMG_SOCK" ) ]] || { cat "$SESSION_DIR/gw.log"; exit 1; }
exec 8>>"$STATE_DIR/skill-versions/sessions.lock"
flock -s 8
python3 -I "$SKILL_TOOL" start < /dev/null
if [[ "$MODE" == chat ]]; then
  python3 -I "$SKILL_TOOL" watch 8>&- </dev/null &
  WATCH=$!
fi
printf 'sandbox:x:%s:%s:Pi:/home/sandbox:/bin/bash\n' "$(id -u)" "$(id -g)" > "$SESSION_DIR/passwd"
printf 'sandbox:x:%s:\n' "$(id -g)" > "$SESSION_DIR/group"
# Launch Pi inside strict bwrap --unshare-net + read-only root + isolated workspace
bwrap 8>&- \
  --unshare-user --unshare-pid --unshare-net --unshare-uts --unshare-ipc --disable-userns --cap-drop ALL \
  --die-with-parent \
  --ro-bind /usr /usr \
  --ro-bind /bin /bin \
  --ro-bind /lib /lib \
  --ro-bind-try /lib64 /lib64 \
  --ro-bind /sbin /sbin \
  --ro-bind /etc/ld.so.cache /etc/ld.so.cache \
  --ro-bind /etc/alternatives /etc/alternatives \
  --ro-bind-try /etc/fonts /etc/fonts \
  --ro-bind-try /etc/ssl/certs /etc/ssl/certs \
  --ro-bind-try /etc/localtime /etc/localtime \
  --ro-bind /etc/nsswitch.conf /etc/nsswitch.conf \
  --ro-bind /etc/hosts /etc/hosts \
  --ro-bind "$SESSION_DIR/passwd" /etc/passwd \
  --ro-bind "$SESSION_DIR/group" /etc/group \
  --ro-bind "$NODE_DIR" /opt/node \
  --ro-bind "$PI_DIR" /opt/pi \
  --ro-bind "$LITE_DIR" /opt/pi-lite \
  "${MOUNTS[@]}" \
  --ro-bind "$ROOT/addons" /opt/addons \
  --ro-bind "$ROOT/tests/verify.mjs" /opt/verify.mjs \
  --bind "$SESSION_DIR/agent" /home/sandbox/.pi/agent \
  --bind "$PREF" /run/pi-display.json \
  --bind "$SOCK_PATH" /run/pi-gw.sock \
  --tmpfs /tmp \
  --proc /proc \
  --dev /dev \
  --chdir /workspace \
  --clearenv \
  --setenv JAVA_HOME /opt/static-tools/jdk \
  --setenv HOME /home/sandbox \
  --setenv FEATURES "$FEATURES" \
  --setenv PATH /opt/node/bin:/opt/pi/bin:/usr/local/bin:/usr/bin:/bin \
  --setenv LANG C.UTF-8 \
  --setenv LC_ALL C.UTF-8 \
  --setenv TERM "${TERM:-xterm-256color}" \
  --setenv PI_CODING_AGENT_DIR /home/sandbox/.pi/agent \
  --setenv PI_IMAGE_PROTOCOL "${PI_IMAGE_PROTOCOL:-kitty}" \
  --setenv PI_GATEWAY_URL http://127.0.0.1:8080 \
  --setenv PI_GW_SOCK /run/pi-gw.sock \
  /bin/bash /opt/pi-lite/inside.sh "$MODE" "$THINKING" "${EXT[@]}" "$@"
if [[ -s "$SESSION_DIR/stop" && "$MODE" == chat ]]; then exit 42; fi

#!/usr/bin/env bash
# Install an isolated read-only Linux Headless Chromium + @playwright/mcp for Safe-ARTEX.
set -euo pipefail
umask 077

STACK_DIR="${STACK_DATA_DIR:-$HOME/.local/share/qwen4-local-stack}"
BDIR="${ARTEX_BROWSER_DIR:-$STACK_DIR/artex-browser}"

NODE_DIR=""
for cand in "${ARTEX_NODE_DIR:-}" "$STACK_DIR/runtime/node" "$HOME/.local/pi-runtime/node"; do
  if [ -n "$cand" ] && [ -x "$cand/bin/node" ] && [ -x "$cand/bin/npm" ]; then
    NODE_DIR="$cand"
    break
  fi
done
if [ -z "$NODE_DIR" ]; then
  echo "[x] WSL Node.js 22+ not found. Run install.ps1 first to install the WSL runtime." >&2
  exit 1
fi
export PATH="$NODE_DIR/bin:$PATH"

mkdir -p "$BDIR/app" "$BDIR/browsers"
cd "$BDIR/app"
if [ ! -f package.json ]; then
  npm init -y >/dev/null 2>&1
fi

echo "[1/3] Installing @playwright/mcp..."
npm install --no-audit --no-fund @playwright/mcp

echo "[2/3] Downloading standalone Linux Chromium into $BDIR/browsers..."
PLAYWRIGHT_BROWSERS_PATH="$BDIR/browsers" ./node_modules/.bin/playwright install chromium

echo "[3/3] Checking Linux shared library dependencies..."
CHROME_BIN="$(find "$BDIR/browsers" -type f \( -name 'chrome-headless-shell' -o -name 'chrome' \) | head -n 1 || true)"
if [ -n "$CHROME_BIN" ]; then
  MISSING="$(ldd "$CHROME_BIN" | grep 'not found' || true)"
  if [ -n "$MISSING" ]; then
    echo "[!] Missing Linux shared libraries for Headless Chromium:"
    echo "$MISSING"
    echo "    Install them in WSL Ubuntu with:"
    echo "    sudo apt-get update && sudo apt-get install -y libnspr4 libnss3 libasound2t64"
    echo "    (On older Ubuntu releases use libasound2 instead of libasound2t64.)"
  else
    echo "ALL_SHARED_LIBS_PRESENT"
  fi
fi
echo "ARTEX_BROWSER_INSTALL_OK: $BDIR"

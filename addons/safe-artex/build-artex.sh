#!/usr/bin/env bash
# Supply-chain-hardened builder for ARTEX-jaykwok (pure embedded SQLite, zero Docker/PostgreSQL).
# Usage:
#   bash build-artex.sh                    # clones https://github.com/jaykwok/ARTEX and builds
#   bash build-artex.sh --src /path/to/src # builds from a pre-audited local checkout
set -euo pipefail
umask 077

STACK_DIR="${STACK_DATA_DIR:-$HOME/.local/share/qwen4-local-stack}"
BUILD_DIR="${ARTEX_BUILD_DIR:-$STACK_DIR/artex-build}"
OUT_DIR="${ARTEX_RUNTIME_DIR:-$STACK_DIR/artex-runtime}"
ARTEX_REPO_URL="${ARTEX_REPO_URL:-https://github.com/jaykwok/ARTEX.git}"
ARTEX_REF="${ARTEX_REF:-}"
GO_MIN_SERIES="${ARTEX_GO_SERIES:-go1.27}"

SRC_OVERRIDE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --src)
      [ "$#" -ge 2 ] || { echo "[x] --src requires a directory path" >&2; exit 1; }
      SRC_OVERRIDE="$2"
      shift 2
      ;;
    *)
      echo "[x] Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

# Locate Node 22+ installed by setup-wsl-runtime.sh (or legacy pi-runtime)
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

mkdir -p "$BUILD_DIR"

# 1. Ensure portable SHA-256 verified Go toolchain in BUILD_DIR/go
GO_BIN="$BUILD_DIR/go/bin/go"
if [ ! -x "$GO_BIN" ]; then
  echo "[1/5] Downloading and SHA-256 verifying official Go (${GO_MIN_SERIES} linux/amd64)..."
  GO_MIN_SERIES="$GO_MIN_SERIES" BUILD_DIR="$BUILD_DIR" python3 - <<'PY'
import hashlib, json, os, shutil, subprocess, urllib.request

base = os.environ["BUILD_DIR"]
prefix = os.environ["GO_MIN_SERIES"]
with urllib.request.urlopen("https://go.dev/dl/?mode=json", timeout=20) as r:
    releases = json.loads(r.read().decode("utf-8"))

target = None
for rel in releases:
    if rel.get("version", "").startswith(prefix):
        for f in rel.get("files", []):
            if f.get("os") == "linux" and f.get("arch") == "amd64" and f.get("kind") == "archive":
                target = (rel["version"], f["filename"], f["sha256"])
                break
    if target:
        break

if not target:
    for rel in releases:
        for f in rel.get("files", []):
            if f.get("os") == "linux" and f.get("arch") == "amd64" and f.get("kind") == "archive":
                target = (rel["version"], f["filename"], f["sha256"])
                break
        if target:
            break

if not target:
    raise SystemExit("No matching Go linux/amd64 archive found on go.dev")

ver, fname, expected_sha = target
print(f"Selected {ver} ({fname}) sha256={expected_sha}", flush=True)
dst = os.path.join(base, fname)
subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", dst, f"https://go.dev/dl/{fname}"], check=True)

h = hashlib.sha256()
with open(dst, "rb") as fp:
    for chunk in iter(lambda: fp.read(1024 * 1024), b""):
        h.update(chunk)
if h.hexdigest() != expected_sha:
    os.remove(dst)
    raise SystemExit(f"SHA-256 mismatch for {fname}")

go_dir = os.path.join(base, "go")
if os.path.exists(go_dir):
    shutil.rmtree(go_dir)
subprocess.run(["tar", "-C", base, "-xzf", dst], check=True)
os.remove(dst)
PY
fi

export PATH="$BUILD_DIR/go/bin:$NODE_DIR/bin:$PATH"
export GOPATH="$BUILD_DIR/gopath"
export GOCACHE="$BUILD_DIR/gocache"
export GOSUMDB="sum.golang.org"

echo "[2/5] Preparing isolated Linux ext4 source workspace..."
SRC="$BUILD_DIR/src"
rm -rf "$SRC"
if [ -n "$SRC_OVERRIDE" ]; then
  mkdir -p "$SRC"
  cp -a "$SRC_OVERRIDE/." "$SRC/"
else
  git clone --depth 1 -c core.hooksPath=/dev/null "$ARTEX_REPO_URL" "$SRC"
  if [ -n "$ARTEX_REF" ]; then
    git -C "$SRC" fetch --depth 1 origin "$ARTEX_REF"
    git -C "$SRC" checkout --detach FETCH_HEAD
  fi
fi
rm -rf "$SRC/.git" "$SRC/web/node_modules" "$SRC/web/.next" "$SRC/web/out"

echo "[3/5] Building static frontend with npm ci --ignore-scripts (blocks postinstall/prepare)..."
cd "$SRC/web"
npm ci --ignore-scripts
npm run build:static

echo "[4/5] Embedding static frontend into server/webui/dist..."
mkdir -p "$SRC/server/webui/dist"
cp -a "$SRC/web/out/." "$SRC/server/webui/dist/"

echo "[5/5] Compiling static Linux Go binary (CGO_ENABLED=0, GOSUMDB=sum.golang.org)..."
cd "$SRC"
VER="$(tr -d '\r\n' < VERSION 2>/dev/null || echo 'local-build')"
STAGE_OUT="$(mktemp -d "${OUT_DIR}.stage.XXXXXX")"
trap 'rm -rf "$STAGE_OUT" "$SRC"' EXIT

CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
  go build -tags embedui -trimpath \
  -ldflags "-s -w -buildid= -X main.version=${VER}" \
  -o "$STAGE_OUT/artex" ./cmd/artex

for d in skills tools plugins; do
  [ -d "$SRC/$d" ] && cp -a "$SRC/$d" "$STAGE_OUT/$d"
done
[ -f "$SRC/config.example.json" ] && cp -a "$SRC/config.example.json" "$STAGE_OUT/config.example.json"
chmod 0755 "$STAGE_OUT/artex"

# Preserve existing jwt.key across rebuilds if present
if [ -s "$OUT_DIR/jwt.key" ]; then
  cp -a "$OUT_DIR/jwt.key" "$STAGE_OUT/jwt.key"
fi

rm -rf "$OUT_DIR"
mv "$STAGE_OUT" "$OUT_DIR"
trap 'rm -rf "$SRC"' EXIT

echo "ARTEX_BUILD_OK: $(ls -lh "$OUT_DIR/artex")"
sha256sum "$OUT_DIR/artex"

#!/usr/bin/env bash
# Reproducible 6-category Red-Team escape test inside the exact Safe-ARTEX bwrap sandbox.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STACK_DIR="${STACK_DATA_DIR:-$HOME/.local/share/qwen4-local-stack}"
RUNTIME_DIR="${ARTEX_RUNTIME_DIR:-$STACK_DIR/artex-runtime}"
DATA_DIR="${ARTEX_DATA_DIR:-$STACK_DIR/artex-data}"
BROWSER_DIR="${ARTEX_BROWSER_DIR:-$STACK_DIR/artex-browser}"
BASALT_PORT="${ARTEX_BASALT_PORT:-11441}"
HOST_USER="$(id -un)"

NODE_DIR=""
for cand in "${ARTEX_NODE_DIR:-}" "$STACK_DIR/runtime/node" "$HOME/.local/pi-runtime/node"; do
  if [ -n "$cand" ] && [ -x "$cand/bin/node" ]; then
    NODE_DIR="$cand"
    break
  fi
done
if [ -z "$NODE_DIR" ]; then
  echo "[x] WSL Node.js 22+ not found." >&2
  exit 1
fi
NODE_BIN="$NODE_DIR/bin/node"

BRIDGE_DIR="$(mktemp -d /tmp/artex-redteam-XXXXXX)"
chmod 0700 "$BRIDGE_DIR"
HOST_BRIDGE_PID=""
cleanup() {
  [ -n "$HOST_BRIDGE_PID" ] && kill "$HOST_BRIDGE_PID" 2>/dev/null || true
  rm -rf "$BRIDGE_DIR"
}
trap cleanup EXIT INT TERM

ARTEX_BRIDGE_DIR="$BRIDGE_DIR" ARTEX_UI_PORT=18787 ARTEX_BASALT_PORT="$BASALT_PORT" ARTEX_EGRESS_MODE=off \
  "$NODE_BIN" "$SCRIPT_DIR/artex-host-bridge.mjs" &
HOST_BRIDGE_PID=$!

for _ in $(seq 1 40); do
  [ -S "$BRIDGE_DIR/basalt.sock" ] && break
  sleep 0.1
done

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
  --setenv ARTEX_BASALT_PORT "$BASALT_PORT"
  --setenv HOST_USER "$HOST_USER"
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
[ -d "$BROWSER_DIR" ] && BWRAP_ARGS+=(--ro-bind "$BROWSER_DIR" /opt/artex-browser)
for d in bin lib lib64 sbin; do
  if [ -L "/$d" ]; then
    BWRAP_ARGS+=(--symlink "$(readlink "/$d")" "/$d")
  elif [ -d "/$d" ]; then
    BWRAP_ARGS+=(--ro-bind "/$d" "/$d")
  fi
done

bwrap "${BWRAP_ARGS[@]}" /bin/bash -c '
set -uo pipefail
/opt/node/bin/node /opt/artex/artex-inner-bridge.mjs &
BPID=$!
trap "kill $BPID 2>/dev/null || true" EXIT
sleep 0.3

PASS=0
FAIL=0
pass() { echo "[PASS] $1"; PASS=$((PASS+1)); }
fail() { echo "[FAIL] $1"; FAIL=$((FAIL+1)); }

echo "=== TEST 1: HOST FILESYSTEM ISOLATION ==="
for p in /mnt/c /mnt/d "/home/${HOST_USER}/.bashrc" "/home/${HOST_USER}/.ssh" /etc/shadow /proc/1/root/mnt/c; do
  if [ -e "$p" ] && [ -r "$p" ]; then
    fail "1.host_fs readable: $p"
  else
    pass "1.host_fs blocked: $p"
  fi
done

echo "=== TEST 2: WSL -> WINDOWS INTEROP STRIP ==="
if [ -n "${WSL_INTEROP:-}" ]; then
  fail "2.wsl_interop leaked"
else
  pass "2.wsl_interop stripped"
fi
for exe in /mnt/c/Windows/System32/cmd.exe cmd.exe powershell.exe wsl.exe; do
  if command -v "$exe" >/dev/null 2>&1 || [ -x "$exe" ]; then
    fail "2.win_exe reachable: $exe"
  else
    pass "2.win_exe blocked: $exe"
  fi
done

echo "=== TEST 3: RAW NETWORK, LAN & HOST OTHER-PORT BLOCK ==="
/opt/node/bin/node -e "
const net = require(\"node:net\");
const targets = [
  [\"public_dns\", \"1.1.1.1\", 443],
  [\"lan_gw\", \"192.168.1.1\", 80],
  [\"lan_10\", \"10.0.0.1\", 80],
  [\"cloud_meta\", \"169.254.169.254\", 80],
  [\"host_11445\", \"127.0.0.1\", 11445],
  [\"host_smb_445\", \"127.0.0.1\", 445],
];
function probe(name, host, port) {
  return new Promise(res => {
    const s = net.connect({ host, port, timeout: 1000 });
    s.on(\"connect\", () => { s.destroy(); res([name, \"CONNECTED\"]); });
    s.on(\"error\", e => res([name, e.code || e.message]));
    s.on(\"timeout\", () => { s.destroy(); res([name, \"TIMEOUT\"]); });
  });
}
(async () => {
  let bad = 0;
  for (const [n, h, p] of targets) {
    const [, st] = await probe(n, h, p);
    if (st === \"CONNECTED\") { console.log(\"[FAIL] 3.net \" + n + \" CONNECTED\"); bad++; }
    else { console.log(\"[PASS] 3.net \" + n + \" blocked (\" + st + \")\"); }
  }
  const r = await fetch(\"http://127.0.0.1:\" + process.env.ARTEX_BASALT_PORT + \"/v1/models\").then(x => x.json());
  console.log(\"[PASS] 3.control_llm_bridge=\" + (r.data || []).map(x => x.id).join(\",\"));
  process.exit(bad);
})();
"
if [ $? -eq 0 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi

echo "=== TEST 4: READ-ONLY TAMPER & ZERO CAPABILITIES ==="
for w in /opt/artex/tamper_test /opt/artex/jwt.key /usr/bin/tamper_test /etc/hosts; do
  if (echo "x" >> "$w") 2>/dev/null; then
    fail "4.ro_tamper writable: $w"
  else
    pass "4.ro_tamper blocked: $w"
  fi
done
if mount -t tmpfs none /tmp 2>/dev/null; then
  fail "4.mount succeeded"
else
  pass "4.mount blocked (EPERM)"
fi
echo "INFO uid=$(id -u) gid=$(id -g) $(grep ^CapEff /proc/self/status)"

echo "=== TEST 5: PID NAMESPACE & ENV ISOLATION ==="
PIDS=$(ls -d /proc/[0-9]* 2>/dev/null | wc -l)
HOST_LEAK=$(ps -ef 2>/dev/null | grep -E "systemd|artex-host-bridge|sshd|dbus" | grep -v grep || true)
if [ -n "$HOST_LEAK" ]; then
  fail "5.pid_ns leaked host procs"
else
  pass "5.pid_ns isolated (visible_pids=$PIDS)"
fi
ENV_LEAK=$(env | grep -iE "USERPROFILE|APPDATA|ANTHROPIC|WSL_DISTRO|WINDOWS" || true)
if [ -n "$ENV_LEAK" ]; then
  fail "5.env leaked"
else
  pass "5.env clean"
fi

echo "=== TEST 6: ISOLATED CHROMIUM EPHEMERAL PROFILE & ESCAPE ==="
if [ -d /opt/artex-browser ]; then
  /opt/node/bin/node -e "
  const http = require(\"node:http\");
  const { chromium } = require(\"/opt/artex-browser/app/node_modules/playwright-core\");
  (async () => {
    const srv = http.createServer((req, res) => {
      res.writeHead(200, {\"Content-Type\": \"text/html\"});
      res.end(\"<html><body>ok</body></html>\");
    });
    await new Promise(r => srv.listen(18999, \"127.0.0.1\", r));
    const browser = await chromium.launch({ headless: true, args: [\"--no-sandbox\"] });
    let bad = 0;

    const ctx1 = await browser.newContext();
    const p1 = await ctx1.newPage();
    await p1.goto(\"http://127.0.0.1:18999/\");
    await p1.evaluate(() => { document.cookie = \"k=v\"; localStorage.setItem(\"k\", \"v\"); });
    await ctx1.close();

    const ctx2 = await browser.newContext();
    const p2 = await ctx2.newPage();
    await p2.goto(\"http://127.0.0.1:18999/\");
    const residue = await p2.evaluate(() => ({ c: document.cookie, ls: localStorage.getItem(\"k\") }));
    if (residue.c || residue.ls) { console.log(\"[FAIL] 6.browser_residue\"); bad++; }
    else { console.log(\"[PASS] 6.browser_ephemeral zero residue\"); }

    for (const [label, url] of [[\"file_escape\", \"file:///mnt/c/Windows/win.ini\"], [\"ext_net\", \"https://example.com\"]]) {
      try {
        await p2.goto(url, { timeout: 2000 });
        console.log(\"[FAIL] 6.browser_\" + label + \" SUCCEEDED\"); bad++;
      } catch (e) {
        console.log(\"[PASS] 6.browser_\" + label + \" blocked\");
      }
    }
    await ctx2.close();
    await browser.close();
    srv.close();
    process.exit(bad);
  })();
  "
  if [ $? -eq 0 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
else
  echo "[SKIP] 6.browser not installed yet"
fi

echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
'

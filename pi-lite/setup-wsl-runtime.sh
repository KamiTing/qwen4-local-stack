#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$HOME/.local/pi-runtime"
NODE_DIR="$HOME/.local/pi-runtime/node"

# Ensure pinned Node v22.23.5 (>= 22.19.0 required by @earendil-works/pi-coding-agent@1.8.0)
NODE_VER="v22.23.5"
NODE_TAR="node-${NODE_VER}-linux-x64.tar.xz"
NEED_NODE=1
if [ -x "$NODE_DIR/bin/node" ]; then
  if "$NODE_DIR/bin/node" -e "const [a,b]=process.versions.node.split('.').map(Number); process.exit((a>22||(a===22&&b>=19))?0:1)" 2>/dev/null; then
    NEED_NODE=0
  fi
fi
if [ "$NEED_NODE" = "1" ]; then
  rm -rf "$NODE_DIR" /tmp/node-dl-$$
  mkdir -p /tmp/node-dl-$$
  curl -fsSL "https://nodejs.org/dist/${NODE_VER}/SHASUMS256.txt" -o "/tmp/node-dl-$$/SHASUMS256.txt"
  curl -fsSL "https://nodejs.org/dist/${NODE_VER}/${NODE_TAR}" -o "/tmp/node-dl-$$/${NODE_TAR}"
  (cd "/tmp/node-dl-$$" && grep "  ${NODE_TAR}$" SHASUMS256.txt | sha256sum -c -)
  tar -xJf "/tmp/node-dl-$$/${NODE_TAR}" -C "/tmp/node-dl-$$"
  mv "/tmp/node-dl-$$/node-${NODE_VER}-linux-x64" "$NODE_DIR"
  rm -rf "/tmp/node-dl-$$"
fi

export PATH="$NODE_DIR/bin:$PATH"
BIN="$HOME/.local/pi-runtime/pi/bin"
mkdir -p "$BIN"
echo "Node: $(node -v)"

# Install official @earendil-works/pi-coding-agent@1.8.0 (has /think & full extension support)
CUR_VER="$("$BIN/pi" --version 2>/dev/null || true)"
if [ "$CUR_VER" != "1.8.0" ]; then
  rm -rf "$HOME/.local/pi-runtime/pi"
  mkdir -p "$BIN"
  npm install -g --prefix "$HOME/.local/pi-runtime/pi" @earendil-works/pi-coding-agent@1.8.0
fi
echo "Pi: $("$BIN/pi" --version)"

# Pre-install static Linux ripgrep (rg) and fd so bwrap --unshare-net never tries to download them
TMP_DIR="/tmp/pi-tools-$$"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT
if [ ! -x "$BIN/rg" ]; then
  curl -fsSL https://github.com/BurntSushi/ripgrep/releases/download/14.1.1/ripgrep-14.1.1-x86_64-unknown-linux-musl.tar.gz | tar -xz -C "$TMP_DIR"
  cp "$TMP_DIR/ripgrep-14.1.1-x86_64-unknown-linux-musl/rg" "$BIN/rg"
  chmod +x "$BIN/rg"
fi
if [ ! -x "$BIN/fd" ]; then
  curl -fsSL https://github.com/sharkdp/fd/releases/download/v10.2.0/fd-v10.2.0-x86_64-unknown-linux-musl.tar.gz | tar -xz -C "$TMP_DIR"
  cp "$TMP_DIR/fd-v10.2.0-x86_64-unknown-linux-musl/fd" "$BIN/fd"
  chmod +x "$BIN/fd"
fi
echo "rg: $("$BIN/rg" --version | head -n 1)"
echo "fd: $("$BIN/fd" --version)"

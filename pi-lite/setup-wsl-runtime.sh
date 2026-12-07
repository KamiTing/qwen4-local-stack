#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$HOME/.local/pi-runtime"
NODE_DIR="$HOME/.local/pi-runtime/node"

# Ensure Node >= 22.19.0 (required by @earendil-works/pi-coding-agent@1.8.0)
NEED_NODE=1
if [ -x "$NODE_DIR/bin/node" ]; then
  NV="$("$NODE_DIR/bin/node" -p "process.versions.node.split('.').map(Number)" 2>/dev/null || true)"
  if "$NODE_DIR/bin/node" -e "const [a,b]=process.versions.node.split('.').map(Number); process.exit((a>22||(a===22&&b>=19))?0:1)" 2>/dev/null; then
    NEED_NODE=0
  fi
fi
if [ "$NEED_NODE" = "1" ]; then
  NODE_TAR=$(curl -fsSL https://nodejs.org/dist/latest-v22.x/SHASUMS256.txt | awk '/linux-x64\.tar\.xz$/ {print $2; exit}')
  rm -rf "$NODE_DIR" /tmp/node-dl-$$
  mkdir -p /tmp/node-dl-$$
  curl -fsSL "https://nodejs.org/dist/latest-v22.x/$NODE_TAR" | tar -xJ -C /tmp/node-dl-$$
  mv /tmp/node-dl-$$/node-* "$NODE_DIR"
  rm -rf /tmp/node-dl-$$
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

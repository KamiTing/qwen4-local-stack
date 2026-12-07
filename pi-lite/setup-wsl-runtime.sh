#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/pi-runtime/node/bin:$PATH"
BIN="$HOME/.local/pi-runtime/pi/bin"
mkdir -p "$BIN"
echo "Node: $(node -v)"
if [ ! -x "$BIN/pi" ]; then
  npm install -g --prefix "$HOME/.local/pi-runtime/pi" @mariozechner/pi-coding-agent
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

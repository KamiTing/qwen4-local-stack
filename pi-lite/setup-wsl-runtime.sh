#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.local/pi-runtime/node/bin:$PATH"
echo "Node: $(node -v)"
if [ ! -x "$HOME/.local/pi-runtime/pi/bin/pi" ]; then
  npm install -g --prefix "$HOME/.local/pi-runtime/pi" @mariozechner/pi-coding-agent
fi
echo "Pi: $("$HOME/.local/pi-runtime/pi/bin/pi" --version)"
# Test connectivity from WSL2 to Windows Basalt on port 11441
if curl -fsS --max-time 2 http://127.0.0.1:11441/v1/models >/dev/null 2>&1; then
  echo "BASALT_HOST=127.0.0.1"
else
  WIN_IP=$(ip route show default | awk '{print $3; exit}')
  echo "WIN_IP=$WIN_IP"
  curl -fsS --max-time 2 "http://${WIN_IP}:11441/v1/models" >/dev/null 2>&1 && echo "BASALT_HOST=$WIN_IP" || echo "BASALT_HOST=UNREACHABLE"
fi

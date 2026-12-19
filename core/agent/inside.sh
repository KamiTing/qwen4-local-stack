#!/usr/bin/env bash
set -euo pipefail
mode=$1; thinking=$2; shift 2
node /opt/pi-lite/sock-bridge.mjs &
for _ in {1..60}; do if (echo > /dev/tcp/127.0.0.1/8080) 2>/dev/null; then break; fi; sleep 0.05; done
if [[ "$mode" == verify || "$mode" == bridge ]]; then exec node /opt/verify.mjs "$mode"; fi
args=(--agent-dir "$HOME/.pi/agent" --provider llamacpp --model qwen4-mtp:128k --thinking "$thinking"
  --offline --no-extensions --no-mcp --no-skills --skill /workspace/.agents/skills --no-context-files
  --session-dir /workspace/.pi-lite/sessions
  --append-system-prompt 'Work in /workspace/projects and /workspace/outputs. Skills in /workspace/.agents/skills are editable. No direct network. Only use registered tools.')
if [[ "$mode" == smoke ]]; then
  echo '{"id":"state","type":"get_state"}
{"id":"commands","type":"get_commands"}' | timeout 30s pi "${args[@]}" "$@" --no-session --mode rpc | node /opt/pi-lite/smoke.mjs
  exit
fi
exec pi "${args[@]}" "$@"

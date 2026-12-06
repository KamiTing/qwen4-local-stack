#!/bin/sh
set -eu
mkdir -p "$HOME/.pi/agent" /workspace/.pi-docker/sessions
cp /opt/pi-sandbox/models.json /opt/pi-sandbox/settings.json "$HOME/.pi/agent/"
exec pi --agent-dir "$HOME/.pi/agent" --provider "${PI_DOCKER_PROVIDER:-llamacpp}" --model "${PI_DOCKER_MODEL:-qwen4-mtp:192k}" --thinking high --offline --no-extensions -e /opt/pi-sandbox/web-tools.mjs --no-mcp --no-skills --no-context-files --session-dir /workspace/.pi-docker/sessions --append-system-prompt 'The only host workspace mounted here is /workspace. Host paths outside /workspace are unavailable. Direct bash network access is blocked, so use web_search and web_fetch when you need online information.' "$@"

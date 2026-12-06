FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends bash git ripgrep fd-find ca-certificates curl python3 python3-requests python3-bs4 python3-yaml && ln -s /usr/bin/fdfind /usr/local/bin/fd && rm -rf /var/lib/apt/lists/*
RUN npm install --global @earendil-works/pi-coding-agent@1.8.0 && npm cache clean --force
WORKDIR /opt/pi-sandbox
COPY gateway.mjs entrypoint.sh models.json settings.json web-tools.mjs ./
RUN chmod 0555 entrypoint.sh
USER 1000:1000
WORKDIR /workspace
ENTRYPOINT ["/opt/pi-sandbox/entrypoint.sh"]

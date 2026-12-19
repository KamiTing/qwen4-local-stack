#!/usr/bin/env bash
set -euo pipefail
umask 077
dest="$HOME/.local/share/qwen4-local-stack/runtime"
[[ "$(uname -m)" == x86_64 ]] || { echo "Linux x86_64 required"; exit 1; }
for tool in curl xz tar python3 flock bwrap; do command -v "$tool" >/dev/null || { echo "Missing $tool"; exit 1; }; done
if [[ -d "$dest" ]]; then
  [[ "$("$dest/node/bin/node" "$dest/pi/bin/pi" --version)" == 1.8.0 ]] || { echo 'Unexpected runtime version. Keep the old tree and review before replacing.'; exit 1; }
  exit
fi
# Reuse only rg/fd when an older Pi installation already provides these utilities.
export PATH="$PATH:$HOME/.local/pi-runtime/pi/bin"
fd=$(command -v fdfind || command -v fd) || { echo 'Install fd-find'; exit 1; }
command -v rg >/dev/null || { echo 'Install ripgrep'; exit 1; }
mkdir -p "$(dirname "$dest")"
stage=$(mktemp -d "$dest.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/app/node" "$stage/app/pi/bin"
cd "$stage"
url=https://nodejs.org/dist/latest-v22.x
curl -fsSL --retry 3 "$url/SHASUMS256.txt" -o sums
awk '$2 ~ /^node-v22\.[0-9]+\.[0-9]+-linux-x64\.tar\.xz$/ {print}' sums > checksum
[[ $(wc -l < checksum) == 1 ]]
archive=$(awk '{print $2}' checksum)
curl -fsSL --retry 3 "$url/$archive" -o "$archive"
sha256sum -c checksum
tar -xJf "$archive" --strip-components=1 -C app/node
export PATH="$stage/app/node/bin:$PATH"
node -e 'if(+process.versions.node.split(".")[1]<19)process.exit(1)'
npm install -g --no-audit --no-fund --prefix "$stage/app/pi" @earendil-works/pi-coding-agent@1.8.0
cp "$(command -v rg)" app/pi/bin/rg
cp "$fd" app/pi/bin/fd
[[ "$(app/pi/bin/pi --version)" == 1.8.0 ]]
mv -T app "$dest"

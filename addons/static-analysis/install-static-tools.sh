#!/usr/bin/env bash
set -euo pipefail
dest="$HOME/.local/share/qwen4-local-stack/static-tools"
mkdir -p "$(dirname "$dest")"
if [[ -x "$dest/ghidra/support/analyzeHeadless" && -x "$dest/corvus/corvus" && -x "$dest/jdk/bin/java" ]]; then exit 0; fi
stage=$(mktemp -d "${dest}.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/download" "$stage/runtime" "$stage/runtime/jdk" "$stage/runtime/corvus"
while read -r digest url; do
    if [ "${1:-}" = "--ghidra-only" ] && [[ "$url" == *corvus* ]]; then continue; fi
    if [ "${1:-}" = "--corvus-only" ] && [[ "$url" != *corvus* ]]; then continue; fi
    file="$stage/download/${url##*/}"
    cached="$(dirname "$0")/static-download/${url##*/}"
    if [ "${1:-}" = "--corvus-only" ] && [ -s "$(dirname "$0")/static-download/corvus-verified.tar.gz" ]; then
        cached="$(dirname "$0")/static-download/corvus-verified.tar.gz"
    fi
    if [ -f "$cached" ] && printf '%s  %s\n' "$digest" "$cached" | sha256sum -c --status; then
        cp -- "$cached" "$file"
    else
        curl -fLsS --connect-timeout 15 --max-time 180 --retry 2 "$url" -o "$file"
    fi
    printf '%s  %s\n' "$digest" "$file" | sha256sum -c
done < "$(dirname "$0")/static-tools.lock"
if [ -f "$stage/download/corvus-linux-x64.tar.gz" ]; then
    tar -xzf "$stage/download/corvus-linux-x64.tar.gz" -C "$stage/runtime/corvus"
    test -x "$stage/runtime/corvus/corvus"
fi
if [ "${1:-}" = "--corvus-only" ]; then
    test -x "$dest/ghidra/support/analyzeHeadless"
    rmdir "$dest/corvus"
    mv -T "$stage/runtime/corvus" "$dest/corvus"
    exit 0
fi
tar -xzf "$stage/download/"OpenJDK*.tar.gz --strip-components=1 -C "$stage/runtime/jdk"
python3 -m zipfile -e "$stage/download/"ghidra_*.zip "$stage/runtime"
mv "$stage/runtime/"ghidra_* "$stage/runtime/ghidra"
chmod +x "$stage/runtime/ghidra/support/"{analyzeHeadless,launch.sh}
find "$stage/runtime/ghidra" -path '*/os/linux_x86_64/*' -type f -exec chmod +x {} +
test ! -e "$dest"
mv -T "$stage/runtime" "$dest"

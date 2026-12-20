#!/bin/bash
set -eu
umask 077
dir="$HOME/.config/homie-g2"
mkdir -p "$dir"
chmod 700 "$dir"
IFS= read -r -s -p 'OpenAI project key (hidden, saved locally for Homie G2): ' key
echo
case "$key" in
  sk-????????????????*) ;;
  *) echo 'No valid key entered. Nothing changed.'; exit 1;;
esac
tmp=$(mktemp "$dir/key.XXXXXX")
printf '%s' "$key" > "$tmp"
unset key
mv "$tmp" "$dir/openai.key"
echo "Homie G2 key saved. You can close this window."

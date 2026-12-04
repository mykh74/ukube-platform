#!/bin/bash
# PostToolUse (Edit|Write|MultiEdit): format the touched file. Never blocks.
path=$(jq -r '.tool_input.file_path // ""')
[[ -f "$path" ]] || exit 0

case "$path" in
  *.go)
    if command -v goimports >/dev/null; then goimports -w "$path"; else gofmt -w "$path"; fi
    ;;
  *.ts|*.tsx|*.js|*.jsx|*.mjs|*.css|*.json)
    dir=$(dirname "$path")
    while [[ "$dir" != "/" && ! -f "$dir/package.json" ]]; do dir=$(dirname "$dir"); done
    [[ -x "$dir/node_modules/.bin/prettier" ]] && "$dir/node_modules/.bin/prettier" --write --log-level warn "$path"
    ;;
esac
exit 0

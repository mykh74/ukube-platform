#!/bin/bash
# PreToolUse (Edit|Write|MultiEdit): block writing secrets or .env files.
# The prototype had a hardcoded API key; this keeps it from coming back.
input=$(cat)
path=$(jq -r '.tool_input.file_path // ""' <<<"$input")
content=$(jq -r '[.tool_input.content, .tool_input.new_string, (.tool_input.edits // [] | .[].new_string)] | map(select(. != null)) | join("\n")' <<<"$input")

case "$(basename "$path")" in
  .env|.env.*)
    [[ "$path" == *.env.example ]] || { echo "Blocked: do not write $path. Secrets stay out of the repo; use .env.example with placeholders." >&2; exit 2; }
    ;;
esac

if grep -Eq 'sk-(ant-)?[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|(api[_-]?key|secret|password|token)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"'][^"'"'"'[:space:]$<{]{12,}["'"'"']' <<<"$content"; then
  echo "Blocked: content for $path looks like it contains a secret. Read it from env/config instead (invariant 9 in CLAUDE.md)." >&2
  exit 2
fi
exit 0

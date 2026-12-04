#!/bin/bash
# PostToolUse: when design.md or a store interface changes, remind Claude to sync docs.
path=$(jq -r '.tool_input.file_path // ""')
case "$path" in
  */docs/design.md)
    msg="docs/design.md changed. Before finishing: run the docs-sync agent so docs/*.md match, and add an ADR in docs/adr/ if this was a decision." ;;
  */internal/storage/*.go|*/internal/api/v2/*.go)
    [[ "$path" == *_test.go ]] && exit 0
    msg="A storage interface or API handler changed. If behavior or contracts changed, run the docs-sync agent (storage-adapters.md / api-reference.md)." ;;
  *) exit 0 ;;
esac
jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'

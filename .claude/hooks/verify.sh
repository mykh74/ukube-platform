#!/bin/bash
# Stop: if source changed since the last green run, build + vet + short tests.
# On failure exit 2 so Claude keeps working instead of declaring "done".
input=$(cat)
[[ "$(jq -r '.stop_hook_active // false' <<<"$input")" == "true" ]] && exit 0

root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
state="$root/.claude/.state"; mkdir -p "$state"
stamp="$state/last-green"
out=$(mktemp); trap 'rm -f "$out"' EXIT
fail=0

changed() { # $1 dir, rest: find name patterns
  local d=$1; shift
  [[ ! -f "$stamp" ]] && return 0
  [[ -n "$(find "$d" \( -name node_modules -o -name .next \) -prune -o -type f \( "$@" \) -newer "$stamp" -print -quit)" ]]
}

if [[ -f "$root/backend/go.mod" ]] && changed "$root/backend" -name '*.go' -o -name go.mod; then
  ( cd "$root/backend" && go build ./... && go vet ./... && go test -short -timeout 120s ./... ) >"$out" 2>&1 || fail=1
fi

if [[ $fail -eq 0 && -d "$root/frontend/node_modules" ]] && changed "$root/frontend" -name '*.ts' -o -name '*.tsx'; then
  ( cd "$root/frontend" && npx tsc --noEmit ) >"$out" 2>&1 || fail=1
fi

if [[ $fail -ne 0 ]]; then
  { echo "Verification failed (build/vet/tests/typecheck). Fix before finishing:"; tail -n 60 "$out"; } >&2
  exit 2
fi
touch "$stamp"
exit 0

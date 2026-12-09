#!/usr/bin/env bash
#
# Unit test: bin/contract-check — the cross-repo contract gate (EDD API-N vs the real code).
# The main failure mode across two repos is drift: the frontend calls what the EDD says, the backend
# serves something slightly different, and each repo's own review looks clean.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CC="$HERE/../bin/contract-check"
EDD="$HERE/fixtures/prd/feature/outputs/edd.md"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_cc.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# Laravel `php artisan route:list --json` shape
cat > "$T/routes.json" <<'EOF'
[
 {"domain":null,"method":"POST","uri":"api/jobs/{job}/invites/preview","name":null,"action":"App\\Http\\Controllers\\Api\\CandidateInviteController@preview","middleware":["api","auth:sanctum"]},
 {"domain":null,"method":"POST","uri":"api/jobs/{job}/invites","name":null,"action":"App\\Http\\Controllers\\Api\\CandidateInviteController@store","middleware":["api","auth:sanctum"]},
 {"domain":null,"method":"GET|HEAD","uri":"api/invites/{token}","name":null,"action":"App\\Http\\Controllers\\Api\\InviteTokenController@show","middleware":["api"]}
]
EOF
mkdir -p "$T/web/src/api" "$T/web/src/pages"
cat > "$T/web/src/api/invites.ts" <<'EOF'
import { client } from './client';
export const previewInvites = (jobId: number, file: File) =>
  client.post(`/jobs/${jobId}/invites/preview`, toForm(file));
export const sendInvites = (jobId: number, rows: Row[]) => client.post(`/jobs/${jobId}/invites`, { rows });
export const getInvite = (token: string) => client.get(`/invites/${token}`);
EOF

out="$("$CC" --edd "$EDD" --routes backend="$T/routes.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 0 ] && ok "matching routes and call sites pass (exit 0)" || { fail "clean contract exit $code"; echo "$out" | sed 's/^/      /'; }
echo "$out" | grep -q 'API-1 .*backend: POST api/jobs/{job}/invites/preview' && ok "API-1 matched to its Laravel route" || fail "API-1 route not matched: $out"
echo "$out" | grep -qE 'API-3 .*frontend: src/api/invites.ts:5' && ok "API-3 call site found in the frontend (file:line)" || fail "API-3 call site not found"
echo "$out" | grep -q 'API-3 .*GET' && ok "GET|HEAD route counts as GET" || fail "GET|HEAD not normalised"

# drift 1: backend renamed the route
sed 's#api/invites/{token}#api/invitations/{token}#' "$T/routes.json" > "$T/routes2.json"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes2.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'MISSING ROUTE: API-3 GET /api/invites/{token}' && ok "a route the EDD names but the backend lacks fails" || fail "missing route not caught (exit $code)"

# drift 2: method changed
sed 's#"POST","uri":"api/jobs/{job}/invites"#"PUT","uri":"api/jobs/{job}/invites"#' "$T/routes.json" > "$T/routes3.json"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes3.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'METHOD MISMATCH: API-2' && ok "a method mismatch fails" || fail "method mismatch not caught (exit $code)"

# drift 3: EDD says auth:sanctum, the route has no auth middleware
sed 's#"middleware":\["api","auth:sanctum"\]}#"middleware":["api"]}#' "$T/routes.json" > "$T/routes4.json"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes4.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'AUTH MISMATCH: API-1' && ok "an endpoint that lost its auth middleware fails" || fail "auth drift not caught (exit $code): $out"

# real Laravel output (seen on laravel/laravel + install:api): middleware is the resolved class,
# `Illuminate\Auth\Middleware\Authenticate:sanctum`, not the alias `auth:sanctum`
sed 's#"auth:sanctum"#"Illuminate\\\\Auth\\\\Middleware\\\\Authenticate:sanctum"#' "$T/routes.json" > "$T/routes5.json"
grep -q 'Authenticate:sanctum' "$T/routes5.json" || fail "test setup: routes5.json lacks the class form"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes5.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 0 ] && ok "the resolved middleware class Authenticate:sanctum satisfies auth:sanctum (real route:list output)" || fail "class-form auth rejected (exit $code): $out"
sed 's#"auth:sanctum"#"Illuminate\\\\Auth\\\\Middleware\\\\Authenticate:web"#' "$T/routes.json" > "$T/routes6.json"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes6.json" --only API-1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'AUTH MISMATCH: API-1' && ok "a different guard (Authenticate:web) is still an auth mismatch" || fail "wrong guard accepted (exit $code)"

# drift 4: the frontend no longer calls API-2
grep -v sendInvites "$T/web/src/api/invites.ts" > "$T/x" && mv "$T/x" "$T/web/src/api/invites.ts"
out="$("$CC" --edd "$EDD" --routes backend="$T/routes.json" --consumer frontend="$T/web")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'NO CALL SITE: API-2 .*frontend' && ok "a consumer repo with no call site for its endpoint fails" || fail "missing call site not caught (exit $code)"

# --only limits the check to some items (e.g. right after one backend step)
out="$("$CC" --edd "$EDD" --routes backend="$T/routes.json" --only API-1)"; code=$?
[ $code -eq 0 ] && ! echo "$out" | grep -q 'API-2' && ok "--only API-1 checks only API-1 (no consumer scan without --consumer)" || fail "--only wrong (exit $code)"

"$CC" --edd "$T/none.md" --routes backend="$T/routes.json" >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "missing EDD exits 2" || fail "missing EDD exit $code"

exit $rc

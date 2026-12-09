#!/usr/bin/env bash
#
# Unit test for bin/build-context (offline; uses a temp fixture context dir).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BC="$HERE/../bin/build-context"
rc=0
ok(){ echo "  ok: $1"; }
bad(){ echo "  FAIL: $1"; rc=1; }

[ -x "$BC" ] || { echo "  FAIL: build-context not executable"; exit 1; }

T="$(mktemp -d)"; mkdir -p "$T/tech-design" "$T/discovery"
printf '# Architecture\n\nNo public write endpoints.\n' > "$T/architecture.md"
printf '# Codebase Scan\n\nGrep app/Models.\n' > "$T/tech-design/codebase_scan.md"
printf '# Module Inventory\n\nHEAVYCONTENT here.\n' > "$T/discovery/modules.md"
printf 'READMEMETA\n' > "$T/README.md"

std="$("$BC" --rules-dir "$T" --standards)"
if printf '%s' "$std" | grep -q "## Project Coding Standards" \
   && printf '%s' "$std" | grep -q "### architecture.md" \
   && printf '%s' "$std" | grep -q "No public write endpoints"; then ok "standards inlines top-level md"
else bad "standards output"; fi
printf '%s' "$std" | grep -q "READMEMETA" && bad "standards leaked README" || ok "standards excludes README.md"

scan="$("$BC" --rules-dir "$T" --codebase-scan)"
if printf '%s' "$scan" | grep -q "## Codebase Scan Guide" && printf '%s' "$scan" | grep -q "Grep app/Models"; then
  ok "codebase-scan inlines codebase_scan.md"; else bad "codebase-scan output"; fi

menu="$("$BC" --rules-dir "$T" --discovery-menu)"
if printf '%s' "$menu" | grep -q "Discovery (menu" && printf '%s' "$menu" | grep -q "modules.md" \
   && ! printf '%s' "$menu" | grep -q "HEAVYCONTENT"; then ok "discovery-menu is an index, not inlined content"
else bad "discovery-menu output"; fi

empty="$("$BC" --rules-dir /no/such/dir --standards)"
[ -z "$empty" ] && ok "missing dir prints nothing" || bad "missing dir should print nothing"

# --- per-repo standards (prd suite): repos/<label>/*.md, only when --repo names it ---
mkdir -p "$T/repos/frontend" "$T/repos/backend"
printf '# React rules\nUse React Query for server state. FRONTENDRULE\n' > "$T/repos/frontend/standards.md"
printf '# Laravel rules\nFormRequest per endpoint. BACKENDRULE\n'      > "$T/repos/backend/standards.md"
printf '# Backend scan\nGrep app/Http. BACKENDSCAN\n'                   > "$T/repos/backend/codebase_scan.md"
std="$("$BC" --rules-dir "$T" --standards)"
printf '%s' "$std" | grep -qE 'FRONTENDRULE|BACKENDRULE' && bad "top-level --standards leaked repos/ content" || ok "--standards alone ignores repos/"
fe="$("$BC" --rules-dir "$T" --standards --repo frontend)"
printf '%s' "$fe" | grep -q '## Project Coding Standards — frontend' && printf '%s' "$fe" | grep -q FRONTENDRULE \
  && ok "--repo frontend adds the frontend standards block" || bad "--repo frontend block missing"
printf '%s' "$fe" | grep -q BACKENDRULE && bad "--repo frontend leaked backend rules" || ok "--repo frontend does not include backend rules"
printf '%s' "$fe" | grep -q 'No public write endpoints' && ok "--repo keeps the shared top-level standards too" || bad "shared standards lost with --repo"
printf '%s' "$fe" | grep -q BACKENDSCAN && bad "codebase_scan.md injected as a standard" || ok "repo codebase_scan.md is not a standard"
sc="$("$BC" --rules-dir "$T" --codebase-scan --repo backend)"
printf '%s' "$sc" | grep -q '## Codebase Scan Guide — backend' && printf '%s' "$sc" | grep -q BACKENDSCAN \
  && ok "--codebase-scan --repo backend adds the backend scan guide" || bad "backend scan guide missing"
both="$("$BC" --rules-dir "$T" --standards --repo backend --repo frontend)"
printf '%s' "$both" | grep -q BACKENDRULE && printf '%s' "$both" | grep -q FRONTENDRULE \
  && ok "--repo is repeatable" || bad "--repo not repeatable"

rm -rf "$T"
exit $rc

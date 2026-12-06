#!/usr/bin/env bash
# Bump clash-verge-rev to a new upstream version and recompute the three hashes.
#
#   ./update.sh 2.5.11
#
# Strategy: put a fake hash in place, let the build fail, read the `got:` hash
# from the error, repeat for src -> pnpm deps -> cargo vendor, then build for
# real. Everything happens against `.#default`.
set -euo pipefail
cd "$(dirname "$0")"

new_version=${1:?usage: $0 <upstream version, e.g. 2.5.11>}
pkg=nix/package.nix
fake='sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='
log=$(mktemp)
trap 'rm -f "$log"' EXIT

[[ -f $pkg ]] || { echo "missing $pkg" >&2; exit 1; }

set_line() { # set_line <pattern> <literal replacement>
  local pattern=$1 replacement=$2
  sed -i "s|^${pattern}.*|${replacement}|" "$pkg"
  grep -q "^${replacement}" "$pkg" || { echo "failed to patch $pkg ($pattern)" >&2; exit 1; }
}

set_version() { set_line '  version = ' "  version = \"$new_version\";"; }

resolve_hash() { # resolve_hash <sed-pattern> <human name>
  local pattern=$1 name=$2 got

  sed -i "s|^${pattern}.*|${pattern}\"${fake}\";|" "$pkg"

  echo "==> resolving ${name} hash ..."
  if nix build .#default --no-link --print-out-paths >/dev/null 2>"$log"; then
    echo "    build succeeded with fake ${name} hash — refusing to continue" >&2
    exit 1
  fi

  got=$(grep -oE 'got: *sha256-[A-Za-z0-9+/=]+' "$log" | tail -n1 | sed -E 's/.*got: *//')
  if [[ -z $got ]]; then
    echo "    could not read a new hash from the build log; last 30 lines:" >&2
    tail -n30 "$log" >&2
    exit 1
  fi

  sed -i "s|^${pattern}.*|${pattern}\"${got}\";|" "$pkg"
  echo "    ${name}: ${got}"
}

set_version
resolve_hash '  hash = ' 'src'
resolve_hash '  pnpm-hash = ' 'pnpm'
resolve_hash '  vendor-hash = ' 'cargo vendor'

echo "==> final build ..."
nix build .#default --no-link --print-out-paths

cat <<EOF

Done: ${new_version}
  - packages  : nix/package.nix
  - service    : check https://github.com/clash-verge-rev/clash-verge-service-ipc/releases
                 and bump the version in nix/service.nix if needed
  - patches    : re-check nix/patches/*.patch still apply, drop update-webpki.patch
                 once upstream ships rustls-webpki >= 0.103.16
EOF

#!/bin/sh
# Deploy Guardrail (pure package, then realm) to the Gno.land Onyx testnet.
#
#   GNOKEY_HOME=...       gnokey keybase directory holding $KEY
#   GNOKEY_PW_FILE=...    file with the key password (read via stdin, never echoed)
#   KEY=deployer          key name (default: deployer)
#   GAS_FEE=100000ugnot   fee per addpkg (Onyx min gas price is 1ugnot per 1000 gas)
#
# Package paths contain the deployer's address and are immutable. The realm
# imports the package by its full path, so the key must be the one in
# p/guardrail/gnomod.toml; the script checks that and stops if it is not.
# To deploy under another address, change the address in both gnomod.toml
# files, the realm's import lines and the tests, and run `gno test` again.
#
# Testnet only: CHAIN defaults to onyx-1 and the script refuses gnoland-1.
set -eu
HOME_DIR="${GNOKEY_HOME:?set GNOKEY_HOME}"
PW_FILE="${GNOKEY_PW_FILE:?set GNOKEY_PW_FILE}"
KEY="${KEY:-deployer}"
GAS_FEE="${GAS_FEE:-100000ugnot}"
CHAIN="${CHAIN:-onyx-1}"
REMOTE="${REMOTE:-https://rpc.onyx.testnets.gno.land:443}"
[ "$CHAIN" = "gnoland-1" ] && { echo "refusing to deploy to mainnet" >&2; exit 1; }

cd "$(dirname "$0")/.."
MOD="$(sed -n 's#^module = "\(gno.land/p/g1[0-9a-z]*/[a-z0-9_]*\)"#\1#p' p/guardrail/gnomod.toml)"
NS="$(printf '%s' "$MOD" | sed -n 's#gno.land/p/\(g1[0-9a-z]*\)/.*#\1#p')"
SUFFIX="$(printf '%s' "$MOD" | sed -n 's#gno.land/p/g1[0-9a-z]*/\([a-z0-9_]*\)#\1#p')"
[ -n "$NS" ] && [ -n "$SUFFIX" ] || { echo "cannot read the namespace from p/guardrail/gnomod.toml" >&2; exit 1; }
ADDR="$(gnokey list -home "$HOME_DIR" | sed -n "s#^[0-9]*\. $KEY .* addr: \(g1[0-9a-z]*\) .*#\1#p")"
[ "$ADDR" = "$NS" ] || { echo "key $KEY is $ADDR but the package namespace is $NS" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for kind in p r; do
  dst="$work/$kind"
  cp -r "$kind/guardrail" "$dst"
  rm -f "$dst"/*_test.gno
  echo "== addpkg gno.land/$kind/$NS/$SUFFIX"
  gnokey maketx addpkg -home "$HOME_DIR" -insecure-password-stdin \
    -pkgpath "gno.land/$kind/$NS/$SUFFIX" -pkgdir "$dst" \
    -gas-fee "$GAS_FEE" -gas-wanted 40000000 -max-deposit 20000000ugnot \
    -broadcast -chainid "$CHAIN" -remote "$REMOTE" "$KEY" < "$PW_FILE"
done
echo "Deployed: https://onyx.testnets.gno.land/r/$NS/$SUFFIX"

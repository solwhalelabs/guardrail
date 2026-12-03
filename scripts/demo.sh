#!/bin/sh
# Demo against the live testnet realm: create a policy, record a payment that
# passes, then three that the policy refuses, then dry-run with Check.
#   GNOKEY_HOME, GNOKEY_PW_FILE, KEY (default deployer): as in deploy.sh
# Prints the result of each call (the string the realm returns) and the tx hash.
set -eu
HOME_DIR="${GNOKEY_HOME:?set GNOKEY_HOME}"
PW_FILE="${GNOKEY_PW_FILE:?set GNOKEY_PW_FILE}"
KEY="${KEY:-deployer}"
CHAIN="${CHAIN:-onyx-1}"
REMOTE="${REMOTE:-https://rpc.onyx.testnets.gno.land:443}"
[ "$CHAIN" = "gnoland-1" ] && { echo "refusing to run against mainnet" >&2; exit 1; }
cd "$(dirname "$0")/.."
MOD="$(sed -n 's#^module = "\(gno.land/p/g1[0-9a-z]*/[a-z0-9_]*\)"#\1#p' p/guardrail/gnomod.toml)"
NS="$(printf '%s' "$MOD" | sed -n 's#gno.land/p/\(g1[0-9a-z]*\)/.*#\1#p')"
SUFFIX="$(printf '%s' "$MOD" | sed -n 's#gno.land/p/g1[0-9a-z]*/\([a-z0-9_]*\)#\1#p')"
RLM="gno.land/r/$NS/$SUFFIX"
# Two recipient addresses: one the policy allows, one it does not.
ALLOWED="${ALLOWED:-g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5}"   # the documented test1 address
OTHER="${OTHER:-g16h3jj82mgycwmj4q723gc76asm62emayf0uarq}"       # Sealbook's documented deployer address

# gk FUNC [-args VALUE]...   (VALUE may be empty; the password comes from a file)
gk() {
  fn="$1"; shift
  gnokey maketx call -home "$HOME_DIR" -insecure-password-stdin -pkgpath "$RLM" -func "$fn" "$@" \
    -gas-fee 100000ugnot -gas-wanted 20000000 -broadcast -chainid "$CHAIN" -remote "$REMOTE" "$KEY" < "$PW_FILE"
}

echo "== Create: cap 100 per payment, 150 per 1000 blocks, cooldown 2 blocks, allow list = one address"
gk Create -args "Demo ops budget" -args ugnot -args 100 -args 1000 -args 150 -args 2 -args 0 -args "$ALLOWED" -args ""
echo "== Spend 60 to the allowed address -> OK"
gk Spend -args 1 -args "$ALLOWED" -args 60
echo "== Spend 60 to a recipient not on the allow list -> NOT_ALLOWED"
gk Spend -args 1 -args "$OTHER" -args 60
echo "== Spend 500 -> OVER_TX_CAP"
gk Spend -args 1 -args "$ALLOWED" -args 500
echo "== Check 100 to the allowed address (read-only; the 60 already spent leaves 90 in the window, so -> OVER_WINDOW)"
gnokey query vm/qeval -remote "$REMOTE" -data "$RLM.Check(1,\"$ALLOWED\",100)"
echo "== Pause, then Check"
gk Pause -args 1
gnokey query vm/qeval -remote "$REMOTE" -data "$RLM.Check(1,\"$ALLOWED\",10)"
gk Resume -args 1
echo "Policy page: https://onyx.testnets.gno.land/r/$NS/$SUFFIX:p/1"

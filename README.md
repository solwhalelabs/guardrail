# 🛡️ Guardrail

**A spending-policy registry on Gno.land.** Write down how much, how often and to whom you are willing to pay: a per-payment cap, a budget per block window, a cooldown, an allow list, a block list, an expiry and a pause switch. Wallets, bots and other realms ask Guardrail *"may this payment go ahead?"* and get a clear yes, or a stable reason code for the no. Every policy has its own page in gnoweb with its rules, what is left of the budget, a dry-run box and an activity log.

Built by **SolWhale Labs** for the DoraHacks *Gnome Tavern* hackathon. Testnet only (Onyx, `onyx-1`). Contact: support@solwhalelabs.com

- **Live app:** https://onyx.testnets.gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2
- **Demo policy page:** https://onyx.testnets.gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2:p/1
- **Dry-run example (100 against the 90 left in the window → refused):** https://onyx.testnets.gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2:p/1?to=g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5&amount=100
- **Package source on chain:** https://onyx.testnets.gno.land/p/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2
- **Code:** https://github.com/solwhalelabs/guardrail
- **Demo video:** [media/guardrail-demo.mp4](media/guardrail-demo.mp4). YouTube link: https://youtu.be/oFmeBs2G8Cs


> The current deployment is **`guardrail2`**. Gno package paths are immutable, so the wording-fixed code went to a new path. The first deployment, `gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail`, is still on chain and is no longer updated.

## Why

Anything that pays on someone's behalf, a team treasury, a DAO working group, a script, an AI agent, needs rules that are *written down somewhere everyone can see*, not buried in one wallet's settings or in a bot's config. The rules need to give reasons ("over the weekly budget, 90 left"), not just refuse. And when something looks wrong, one switch has to stop everything.

Guardrail is that rulebook. It is deliberately small: a policy, a verdict, a meter and a log.

## What it does

- **Create(name, denom, perTx, windowBlocks, windowMax, cooldown, expiresAt, allowCSV, blockCSV)** registers a policy you own. `0` switches a rule off.
- **Check(id, recipient, amount)** is a read-only dry run that anyone, including other realms, can call. It returns `OK` or `CODE: detail`.
- **Spend(id, recipient, amount)** is called by the owner or an operator to record a payment. If the payment passes, the window budget and cooldown are metered. If not, nothing is metered, the refusal is logged, and the reason comes back as the return value.
- **SetLimits / SetLists / SetOperator / Pause / Resume** are owner-only. An operator (a bot, a multisig, a realm) can record spends but can never edit or pause the policy.
- **Reason codes**, checked in this order, first failure wins: `PAUSED`, `EXPIRED`, `BAD_AMOUNT`, `BAD_RECIPIENT`, `BLOCKED`, `NOT_ALLOWED`, `OVER_TX_CAP`, `COOLDOWN`, `OVER_WINDOW`. A pass is `OK`.
- Windows are **tumbling** (a fresh budget opens when the last one runs out), measured in block heights.
- Pages: home `""`, policy `:p/<id>` (with `?to=<g1…>&amount=<n>` for a dry run), owner `:o/<g1…>`.

## How it differs from our other two Gnome Tavern entries

| | What it is | State | Core idea |
|---|---|---|---|
| **TabTally** | A bill-splitting realm for shared expenses | Who owes whom | Settling up between friends |
| **Sealbook** | An on-chain notary: file fingerprints and attestations | Append-only records of claims | Proof that a claim was made, by whom, when |
| **Guardrail** | A spending-policy registry and meter | Mutable policies, a usage meter, an activity log | A rule engine that answers "may this payment go ahead?" with a reason |

Different problem, different data model, different code: Guardrail has a rule evaluator, a rolling budget and an owner/operator permission model that neither of the other two has. It shares only our habits: a pure package for the logic, a thin realm for state and Render, strict text validation and a deploy script. The repositories are separate and none of the code is copied between them.

## How to use

1. Open the live app and follow **Create a policy** (or call `Create` with gnokey on `onyx-1`).
2. Optionally name an operator. Before paying, call **Check**. After a payment passes, the owner or operator calls **Spend** to meter it.
3. Pause the policy from its page if anything looks wrong.

Example, with gnokey:

```sh
gnokey maketx call -pkgpath gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2 -func Create \
  -args "Team ops" -args ugnot -args 100 -args 1000 -args 150 -args 2 -args 0 \
  -args "g1…allowed" -args "" \
  -gas-fee 100000ugnot -gas-wanted 20000000 -broadcast -chainid onyx-1 \
  -remote https://rpc.onyx.testnets.gno.land:443 <key>
```

## Setup

```sh
# toolchain: gno v1.8 (gno, gnokey), GNOROOT pointing at a gno source checkout
export PATH=$HOME/.gno/bin:$PATH GNOROOT=$HOME/.gno/src
gno test -v ./p/guardrail ./r/guardrail     # 19 + 10 tests

# deploy (testnet only; the script refuses gnoland-1)
GNOKEY_HOME=… GNOKEY_PW_FILE=… ./scripts/deploy.sh
GNOKEY_HOME=… GNOKEY_PW_FILE=… ./scripts/demo.sh   # the demo calls shown below
```

## How it is built

- `p/guardrail` (pure package, no chain access): `Policy`, `Usage`, `Verdict`, `Evaluate`, `Apply`, `Roll`, `Remaining`, plus validation: names must be one line with no control, invisible or bidi characters (they are rejected, not silently stripped), strict denom and address parsing, sorted de-duplicated address lists (max 30 per list), limits capped at 1e15 so sums cannot overflow.
- `r/guardrail` (realm): avl trees for policies and per-owner lists, gno v1.8 `cur realm` entry points, bounded activity log (latest 25 lines per policy), at most 20 policies per address, and Render with sanitised user text (gnoweb @-mention and bare-address autolinks are defused).
- Tests: 19 in the package (every rule, rule order, a 2,000-step invariant sweep that checks the cap, cooldown, window budget and recipient rules against an independent tally, validation and sanitising) and 10 in the realm (permissions, operator limits, metering across windows, read-only Check, bounded log, markdown injection). I also broke four of the rules on purpose to check the tests notice: they did.

## Live on the Onyx testnet

| What | Value |
|---|---|
| Chain | `onyx-1` |
| Deployer | `g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9` (a throwaway testnet key made for this project) |
| Package `gno.land/p/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2` | tx `jQvs/ktWYWbYnZghNkzKNoy2aoX7TTyw/qvWzfaH5Dc=`, height 1594884 |
| Realm `gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2` | tx `kwTnYa7wtzKidXISfrXFC/apSZMtQjOhjxVxKbSrrUc=`, height 1594885 |
| Demo: Create policy #1 | tx `Fs+hM04sFt87ELvZKf7kwaA1SgY8xAZkel93cPKhy2c=` (height 1594902) |
| Demo: Spend 60 to the allowed address → `OK` | tx `xj23HkLxBrg24f9gTMAt48pat0uTOW/lzYJPyrSZQT4=` |
| Demo: Spend 60 to another address → `NOT_ALLOWED` | tx `cQIQ2kZhkWfcVoEkxoe6Rh0wA5UXXPa0eRmGLgSN1f0=` |
| Demo: Spend 500 → `OVER_TX_CAP` | tx `NosU6VdNuj7A8Ysx1syjydTXseOr8nSpFamg30txGHU=` |
| Demo: Check 100 → `OVER_WINDOW: … 90 left` | read-only query, no tx |
| Demo: Pause (Check → `PAUSED`) then Resume | txs `WCKv+fN/CURuHuJI2Xnv3yInfnHiuiJdKQmj6wmmbw0=`, `8FtbkiZAQ7I4lSOTcS3Qk+H56RiGeOpxc8DOmVzlbJY=` |

Tx hashes are base64, as `gnokey` prints them. The deployed source files (sha256, equal to the files in this repo):

| File | sha256 |
|---|---|
| `policy.gno` | `6646d9d832f1663400dc99157d0bd6f1683de5ab420647de47162bc950026188` |
| `validate.gno` | `da845a890be4028a000e21fd604ef940354491233325a625f7aeb14f741e1c7a` |
| `guardrail.gno` | `43c610d40d0c3fc8e97672ff3cf9c228f1170654c411d4daadbc393a3f626154` |
| `render.gno` | `2e19f16b1a2a576ad4b68c9ebd172c23e25fe9f6173b8d1e1162712f51116d05` |

## Honest limits

- **Testnet only** (Onyx, `onyx-1`). Not on mainnet. Testnet state may be reset.
- **Guardrail does not hold or move coins, and it cannot stop a wallet that never asks.** It records and decides; a payer has to call `Spend` and send only when it returns `OK`. It is a shared rulebook and meter, not custody. The `denom` is a label, not a checked coin.
- **Demo data is ours.** Policy #1 and every call above were made by SolWhale Labs from one throwaway testnet key, using well-known testnet addresses as recipients, and nothing was paid to them. No outside users are claimed.
- Cross-realm use is designed in but **not tested on chain**: `Check` is a plain exported function a realm can import, and a realm address can be set as a policy's operator. The realm tests use user callers only.
- One operator per policy, tumbling (not sliding) windows, block heights instead of wall-clock time, plain `int64` amounts, no per-recipient limits.
- **Storage costs real testnet GNOT.** Callers pay Gno's storage deposit: in the demo, `Create` stored about 7 KB (0.7 GNOT) and each later call about 0.07 GNOT. The demo script also set a 5 GNOT gas fee per call, which the chain charged in full, so the demo spent about 38 of the 50 testnet GNOT from the faucet; the gas used was only 5.8 to 6.5 M, so a fee of 100,000 ugnot is plenty (the scripts now use that). Refusals are logged, so they cost storage too; the log is capped at 25 lines per policy.
- **Built with AI assistance** (code, tests and docs). No independent code review has been done.

## License

MIT, SolWhale Labs.

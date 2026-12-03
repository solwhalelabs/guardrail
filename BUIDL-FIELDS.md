## Project name / BUIDL name

Guardrail

(Does not start with "Gno".)

## Brief (256 characters or fewer)

A spending-policy registry on Gno.land. Set a per-payment cap, window budget, cooldown, allow/block lists, expiry and a pause switch. Wallets, bots and realms Check a payment and get OK or a reason code. Per-policy pages and activity log. By SolWhale Labs.

(256 characters.)

## Track(s)

None. The hackathon has no required tracks. Guardrail is entered as a realm and small working demo on the Gno.land Onyx testnet.

## Longer description

**Problem.** Anything that pays on someone's behalf, such as a team treasury, a DAO working group, a script or an AI agent, needs spending rules that everyone can read. Today those rules sit inside one wallet's settings or a bot's config. They give no reason when they refuse, and there is no single switch to stop a runaway payer.

**Solution.** Guardrail is a small spending-policy registry that runs on chain and renders in gnoweb. An owner registers a policy: a per-payment cap, a budget per block window, a cooldown between payments, an allow list and a block list of recipients, an expiry height and a pause switch. Anyone can ask whether a payment would pass, and the answer is always `OK` or a stable reason code with the numbers behind it (for example `OVER_WINDOW: 100 is above the 90 left in this window`).

- **Create(...)** registers a policy you own. `0` switches a rule off.
- **Check(id, recipient, amount)** is a read-only dry run that anyone, including other realms, can call.
- **Spend(id, recipient, amount)** is called by the owner or a named operator (a bot, a multisig, a realm). A passing payment is metered against the window budget and cooldown. A refused one is not metered, but it is logged, and its reason is returned to the caller.
- **SetLimits / SetLists / SetOperator / Pause / Resume** are owner-only. An operator can record spends but can never change the rules.

Guardrail does not hold or move coins. It is the shared, inspectable rulebook that payers consult before they send.

**How it works.** A pure package (`gno.land/p/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2`) holds the rule engine: `Evaluate` checks the rules in a fixed order (`PAUSED`, `EXPIRED`, `BAD_AMOUNT`, `BAD_RECIPIENT`, `BLOCKED`, `NOT_ALLOWED`, `OVER_TX_CAP`, `COOLDOWN`, `OVER_WINDOW`), and `Apply` and `Roll` run a tumbling window budget. It also validates input: names with control, invisible or bidi characters are rejected, addresses and denoms are parsed strictly, address lists are sorted and capped at 30, and limits are capped at 1e15 so sums cannot overflow. The realm (`gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2`) holds policies in avl trees, uses the gno v1.8 `cur realm` entry points, keeps a bounded activity log (25 lines per policy), and renders the home page, a page per policy (rules, budget left, dry-run box via `?to=<g1…>&amount=<n>`, activity log) and a page per owner. User text is sanitised and gnoweb's @-mention and address autolinks are defused.

**Different from our other two entries.** TabTally splits bills between friends; Sealbook notarises file fingerprints and claims. Guardrail is a third, separate project: mutable policies, a rule evaluator, a rolling budget and an owner/operator permission model. No code is shared between the three repositories.

**Live on the Onyx testnet (`onyx-1`).**

- App: https://onyx.testnets.gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2
- Demo policy: https://onyx.testnets.gno.land/r/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2:p/1
- Package: https://onyx.testnets.gno.land/p/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2
- Deploy and demo transactions (hashes) are listed in the README.

**Tests.** `gno test -v ./p/guardrail ./r/guardrail`: 19 package tests (every rule, rule order, a 2,000-step invariant sweep against an independent tally, validation) and 10 realm tests (permissions, operator limits, metering across windows, read-only Check, bounded log, markdown injection). Breaking four of the rules on purpose makes the tests fail.

**Repo and demo.**

- Public repository: https://github.com/solwhalelabs/guardrail
- Demo video: media/guardrail-demo.mp4. YouTube link: TBD

**Honest limits.**

- **Testnet only** (Onyx). Not on mainnet. Testnet state may be reset.
- **Guardrail cannot stop a wallet that never asks.** It records and decides; a payer must call Spend and send only on `OK`. It never holds coins, and `denom` is a label.
- **Demo data is ours:** one policy and a handful of calls made by SolWhale Labs from one throwaway testnet key. No outside users are claimed.
- Cross-realm use (another realm calling `Check`, or a realm as operator) is designed in but not tested on chain.
- One operator per policy, tumbling (not sliding) windows, block heights instead of wall-clock time, no per-recipient limits.
- Callers pay Gno's storage deposit; refusals are logged and cost storage too.
- **Built with AI assistance.** No independent code review has been done.


## Organiser form answers (DoraHacks Gnome Tavern)

### Q4 — Is this a new project, or one started before Gnome Tavern? (required)

New project, built for Gnome Tavern (Onyx deploy 3 Dec 2026).

### Q5 — Gno.land wallet address for prize payout (optional)

(Left blank.)

A Gno.land payout address is optional at submission and is only required if we win. Do not enter a wallet on the form. If we win, CEO must approve a dedicated Gno.land address.

### Q7 — Country of residence (required)

Cyprus

### Q8 — Contact (required)

`support@solwhalelabs.com`

### Q9 — If your project wins, can one team member complete identity verification (KYC) before payout? (required)

Yes. Verification is only for winners, before payout, as the hackathon rules state. Do not start a KYC or ID step at filing.

By SolWhale Labs. Contact: support@solwhalelabs.com

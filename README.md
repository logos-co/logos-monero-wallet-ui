# logos-monero-wallet-ui

`monero_wallet_ui` — the Monero wallet, as one app: balances, a reviewed send, receive addresses
with a QR, activity, and the wallet management (create · restore · open · close · change password ·
show seed) that Monero GUI keeps under Settings and every Monero wallet ships in the same window.

## Why one app, when the EVM wallet is three

EVM splits its keystore surface off because one vault holds many accounts, several UIs share it,
and **every signature needs the vault password** — so a separate approval surface is a real gate.
None of that transfers to Monero:

- one wallet file is one seed, and the engine holds exactly one open wallet at a time;
- the password is a once-per-session **unlock**, not a per-signature credential, so once a wallet is
  open there is nothing for a signer surface to approve;
- there is no DApp ecosystem asking this wallet to sign.

What actually lets a second app share the open wallet is the **module layer** — `monero_wallet_backend`
and `monero_wallet_core_module` — not the number of UIs. That is untouched.

## Secrets

The wallet password crosses as a **SLOT argument** only; the seed and view key are **SLOT return
values** only, shown once and dropped, and cleared whenever the wallet closes or the user leaves
Settings. Never a `PROP`: a PROP is cached in the replica and broadcast to every connected replica,
so a secret in one leaks by construction.

`scripts/check-rep-passwords.py` in `logos-workspace` owns that rule and lists this repo under
`SECRET_SLOTS` (secret SLOTs permitted, any secret PROP refused). **It does not run against this
repo yet**: the gate reports it as `SKIPPED` until the repo is registered as a workspace submodule,
so treat the rule as agreed and locally tripwired, not as enforced. The doctest carries a
deliberately wider substring check in the meantime. Every password field sets
`passwordMaskDelay = 0`.

The review step governs **broadcast**: the engine signed when it built the preview. Nothing here is
offline signing.

## Intents

The app **provides** four Monero capabilities so another app can reach this wallet:

| intent | shape |
|---|---|
| `monero.wallet.unlock` | `{ wallet }` — opens the password sheet for that wallet, answers when the open settles |
| `monero.accounts.manage` | `handoff: true` — brings wallet management up and leaves the user here |
| `monero.wallet.send` | `{ address, amount }`, `handoff: true` — fills the Send tab with that address and amount and shows it, under a line saying which app filled it. The person presses Review, checks and confirms here; the request itself sends nothing. Answers on arrival (see below) |
| `monero.wallet.review_send` | `{ requestId }` — puts a send the requester prepared with `monero_wallet_backend.prepare_send` on the review sheet, saying which module prepared it. The person confirms or cancels here; the requester never confirms. Answers when the send settles (see below) |

`monero.wallet.send` in detail:

- Both params are **strings**. `amount` is XMR with at most 12 decimal places (`"0.0005"`), never a float.
- **`bad_request`**: a missing or non-string param, an address that is empty, contains whitespace or is over 256
  characters, or an amount that fails the Send form's pattern or is zero. The address is checked against the
  active network when the person presses Review, by `prepare_send`.
- **`view-only wallet`**: the open wallet cannot spend. **`busy`**: a send is on screen; it is never overwritten.
  Address and amount typed but not yet reviewed *are* replaced.
- **ok** otherwise. With no wallet open, the fill waits for one, but only for ten minutes and only on the network
  it arrived on; after that, or if the wallet that opens is view-only, it is dropped.
- It is not published to the web (`"web"` is not set), so a `basecamp://` link cannot raise it.

`monero.wallet.review_send` in detail:

- **Answers**: `{ requestId, txids }` once broadcast (`txids` is the backend's string, as the sheet shows it);
  `cancelled` when the person cancels, dismisses, or closes the wallet first; `unknown` when the broadcast may or
  may not have gone out, so the requester never retries it blindly; otherwise the backend's error, such as
  `preview expired`.
- **Refusals**: `bad_request` (no `requestId` string), `no wallet open`, `busy` (a send is on the sheet, or another
  hand-over is being adopted), `unknown request` (the backend does not know it, or it is no longer preparing or
  previewed), `not your request` (the backend recorded another module as the one that prepared it: only that
  module may hand it over).
- **The requester's side**: call `prepare_send` right before raising this, since a preview expires after 120 s,
  and call `cancel_send` on any refusal. The backend holds one send in flight, so an abandoned one blocks every
  send, this wallet's own included, until it expires.
- While the hand-over is on the sheet, the Send form above it is hidden: its fields hold what the person typed,
  not what they are approving.
- The sheet says **"Prepared by <module>"** from the backend's own record of who called `prepare_send`
  (`send_status.requester`). A backend too old to record it reports none: the hand-over is then accepted and the
  sheet says only which app sent it here for review.

Of those four it **uses** none: managing wallets is a screen here, not a trip to a second app. A self-provided
intent would dispatch to itself anyway, and the shell raises a chooser for every other case.

It **uses** `monero.node.configure`: the node sheet's **Open Monero Node…** hands off to the
app that runs the local node (`monerod_ui`). It also **uses** `tor.manage`: **Manage Tor…**, beside
the Tor that comes with Logos, hands off to the Tor app.

### Two paths

Basecamp routes intents two ways, and each sees only its own providers:

- An app that asks from its QML view (`logos.request`) reaches this app's **view**, which answers
  as above.
- A module that asks through `intents_module` reaches this app's **backend**,
  `monero_wallet_ui_backend`, whose `deliver()` gives the same answers and shows the person what
  arrived through the view: the open sheet, the Send tab filled in, the send on the review sheet.
  Three things differ: `intents_module` passes on only `cancelled`, `bad_request` and `failed`, so
  every other refusal or outcome above (`busy`, `no wallet open`, `unknown`, …) reaches the
  requester as `failed`, its reason in the log; closing the open sheet without opening answers an
  unlock `cancelled` (on the QML path it waits for the next open); and a second unlock ends the
  first on screen. An unlock for the wallet whose open is already running is answered by that
  open, and one whose open is running is not ended by a second; one still on screen when
  `intents_module` gives up on it (10 minutes) leaves the screen unanswered.

The two it uses stay on the QML path: the released `monerod_ui` and `tor_ui` answer them only
from their views.

## Backend

The backend runs as the core module `monero_wallet_ui_backend` (`"backend": "module"`), not in
ui-host, and only this app's view and `intents_module` may call it. `monero_wallet_backend` takes
that backend as its custodian and approver (open, create, restore, Use Tor for, broadcast,
close…); a release that still names `monero_wallet_ui` refuses those calls as `not authorized`.

`nix run .#ui-tests` runs `tests/*.mjs` in Basecamp: the backend loads as a restricted core module
(`backend-module.mjs`), `intents_module` delivers the four intents to it (`intents.mjs`, with the
fixture app in `tests/fixtures/intent-probe`), and at a phone's width the Wallets screen and its
sheets fit (`narrow-width.mjs`). `nix flake check` checks that the backend takes deliveries
(`intent-provider`), and the unlock requests' bookkeeping without Qt (`unlock-book`).

## Networks

The network chip in the title row shows the network and its state ("stagenet · Over Tor",
"stagenet · Catching up 99%"); it opens the **Network** sheet, whose picker selects the network. The
picker is enabled only while no wallet is open, opening or closing. The Wallets screen lists wallets for the selected network. Select Stagenet to
open a Stagenet wallet; opening it by name while Mainnet is selected is refused. Unverified wallet
files remain visible until the engine checks their network when opened. The picker and Settings show
the open wallet's network.

## Where the chain comes from

The node sheet (Node, on the Wallets screen) is one decision, read top to bottom, kept per network
by `monero_node_module`, "Use Tor for" included. It is the one place this is set, in words
shared with the Bitcoin and Zcash wallets. Only what the choice uses is shown under it, and the radios are the state:
there is no "Use it" or "Connect to".

- **Your own node** (Most private), its benefits and costs behind an "i":
  - **In Logos:** the node `monerod_module` runs (local mode), with its state and **Open Monero
    Node…**. Offered when it can serve the network. The wallet's connection never leaves the
    computer, so there is no Tor here; the node's peer connections are set in the Monero Node app.
    Start the node before opening a wallet: the engine connects when a wallet opens.
  - **At an address:** a node you run elsewhere, with an optional login. The address decides,
    shown under the field: on your network "Reached directly. Tor can't reach your network.", an
    onion "Always reached through Tor.", anywhere else a **Reach it through Tor** switch, on by
    default. Which Tor shows where Tor is used. Stored with `own: true` and `reachThroughTor`; "Use
    Tor for" does not apply to it. **Trusted daemon** shows only for a loopback address, the only
    place the engine honours it.
  - **Sending payments**, for the node stored, while the form shows it and the node module sends
    `sends`: **Through a public node, over Tor** (the network's onion node; none on regtest) or
    **Through your node**, each with an "i". Recommended follows `localSendsRecommended`: your node
    in Logos while the Monero Node app sends over Tor, else the public node. A pick is stored at
    once (`setLocalSends`, the backend's `set_local_sends`), as Use Tor for is; a refusal shows
    under it.
  - **Your node is waiting for Tor**, above the tabs, while your node in Logos sends over Tor but
    has no Tor peer yet or needs a restart for a moved Tor port (its status `txProxyWaiting`; the
    notice shows its `txProxyReason`) and payments go through
    it. A payment sent then is accepted by your node and held in its pool until it reaches Tor,
    never sent over the ordinary network; the wallet lists it as pending, and the Send tab says
    "Handed to your node, which holds it until it reaches Tor." **Open Monero Node** raises
    `monero.node.configure`.
- **Public sources**, nodes run by other people:
  - **A node picked for you:** the node module's seeded node, moved by health on mainnet. Saved as
    `source: "default"`, so the node module, not this form, supplies the address.
  - **A node you choose:** a direct address and an optional address over Tor. A login stored for
    that address stays with it; a new address drops it. An address on your own network with no
    address over Tor is saved as your own node.
  - **Use Tor for:** Everything (`all`), Only what identifies you (`identifying`, recommended),
    Nothing (`none`), each with what happens, pros and cons behind its "i", worded for the choice above. It is
    kept for the active network and stored at once.
  - **Which Tor**, unless Nothing: the Tor that comes with Logos, with its status from
    `node_health` and **Manage Tor…**, or your own Tor's SOCKS address. Tor routes refuse to
    connect without Tor.
- **Done** stores the choice on screen if it changed, then closes Node; a refused save shows on
  the Wallets screen. A hidden field sends what is stored, never its edits, and never blocks Done: In Logos keeps the stored remote half, and an empty own Tor matters only
  while Which Tor shows. The sheet is read-only, with "Close the wallet to change this.",
  while a wallet is open, opening or closing. Settings shows the stored choice in the sheet's shape, read-only.
- **One question first, per network:** while the node says `torUseChosen: false` for the active
  network, the Wallets screen asks "Connect to stagenet" with **Use recommended** (one tap: Only what
  identifies you, or Everything when that is stored) and **Customise…** (the Network sheet); Add wallet
  waits until then. An install that connected directly before is told so, in both places. In the
  sheet the choice isn't saved yet and its button reads **Save**: it stores the checked Use Tor for, the node's current `torUse` (a fresh
  install's Only what identifies you, or an existing install's routing, so a first save never
  weakens it), then the node on screen, and closes. Picking another mode saves it at once. A
  refusal shows in the sheet, which stays open. A backend without `tor_use` never asks.
- **An open wallet** shows its route in the network chip; catching up directly and waiting for Tor
  also get a line under the title, since they hold sends back. While it
  catches up or waits, Send says "You can send once the wallet has moved to Tor." and
  Review is off; the backend refuses `prepare_send` with `waiting_for_tor` either way.

`ci/states.qml` drives these states against a fake backend (CI Gate C), with the Qt that
`flake.lock` pins through logos-nix, and then every open-wallet screen, sheet and the address menu at
a phone's width. `doctests/assert_local_node.py` drives In Logos against a
running `monerod_module`, and without it (`--absent`).

## QR

Drawn as plain `Rectangle`s from a module matrix computed with nayuki's `qrcodegen` (MIT, vendored):
the design system has no QR control, Basecamp's `ui_qml` sandbox blocks every URL import (`data:`
URIs included, so an `Image` cannot show one), and a `Canvas` never receives `paint()` inside a
Basecamp plugin view.

# ADR-0002: One network chip, and the Network sheet

- Status: Proposed
- Date: 2026-11-30
- Scope: `monero_wallet_ui` (QML only)

## Context

The header had a network dropdown, a sync chip with block heights, a node chip with milliseconds, and a status line repeating the wallet name and percentage. The same state was said three times, in engine terms.

## Decision

One `LogosBadge` chip, as in the Bitcoin wallet: "<network> · <state>" with state in words (Not set up, Catching up 99%, Syncing, Waiting for Tor, Over Tor, Synced, Your node, Not connected, Unreachable). Green on mainnet, orange on test networks, yellow while something waits, red when it fails. Heights and the node line move to its tooltip. It opens the sheet, renamed **Network**, which now holds the network picker. The status line goes; the route line stays only while it holds sends back (catching up, waiting for Tor).

## Consequences

The tests read the chip (`networkChip`) instead of `syncChip` / `nodeChip` / `statusLine`. `nodeLine()` stays for the tooltip and Settings details.

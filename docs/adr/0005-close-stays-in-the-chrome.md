# ADR-0005: Close wallet stays in the title row

- Status: Proposed
- Date: 2026-11-30
- Scope: `monero_wallet_ui` (QML only)

## Context

Bitcoin moved Close wallet into its Network sheet, because picking another account closes the open one. Monero has no account picker: closing is the only way back to the wallet list, and the doctest relies on it being on screen.

## Decision

Keep **Close wallet** in the title row while a wallet is open. The greyed network dropdown that sat beside it is gone (ADR-0002). The wallet's name is said once, in the line under the title ("Wallet “test”").

## Consequences

Lock (as in the Ethereum wallet) doesn't fit: closing unloads the wallet file, it doesn't keep it open locked.

# ADR-0009: Receive: a fresh address first, one copy, readable app labels

- Status: Proposed
- Date: 2026-11-30
- Scope: `monero_wallet_ui` (QML only)

## Context

Receive led with the primary address and showed it three times (top line, payment URL, row #0) with two copy buttons. Sub-address labels written by another app showed raw ("muster:req-cb2147c9d0f…"). Every row had two text buttons and the new-address label field was always open.

## Decision

Receive selects the newest sub-address nobody has paid yet, once per open wallet, and says why each payer gets their own address. The engine has no "used" flag, so used means "received a payment" in Activity; sub-addresses another app labelled are never picked. One address, one QR, one primary Copy; "Copy payment request" only once an amount is asked. "Your addresses" lists each with its label, the address under it, a copy icon and a Label link; index 0 reads "Main address". A label shaped "app:rest" shows the app as a badge and the rest as the label. **New address** opens the label field.

## Consequences

Whether apps should create sub-addresses without the person seeing it is a question for the backend (ecosystem #281), not decided here.

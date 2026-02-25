# ChainPulse — Stacks Analytics Dashboard

ChainPulse is a trustless, on-chain analytics data layer for the Stacks ecosystem. It enables authorized off-chain indexers (reporters) to write structured network metrics directly to the blockchain, where they are permanently readable by anyone — no API keys, no middlemen.

---

## Overview

ChainPulse tracks three categories of on-chain data:

- **Network Snapshots** — per-block summaries of transaction volume, active wallets, STX price, and stacking participation
- **Contract Tracking** — monitored smart contracts with call counts and category labels (e.g. `defi`, `nft`, `dao`)
- **Wallet Stats** — per-wallet activity records including transaction history and stacking status

---

## Architecture

### Roles

| Role | Description |
|------|-------------|
| `CONTRACT-OWNER` | The deployer. Can register and deactivate reporters. |
| `reporter` | An authorized principal (e.g. an indexer service) that can write data. |
| Public | Anyone can read all stored data via read-only functions. |

### Data Maps

| Map | Key | Description |
|-----|-----|-------------|
| `reporters` | `principal` | Reporter registry with activity status and submission count |
| `network-snapshots` | `snapshot-id` | Per-block network health snapshots |
| `tracked-contracts` | `contract-id` | Monitored contracts with call metrics |
| `contract-index` | `contract-principal` | Reverse lookup from principal to contract-id |
| `wallet-stats` | `principal` | Per-wallet transaction and stacking history |

---

## Public Functions

### Owner Only

```clarity
(register-reporter (reporter principal) (name (string-ascii 64)))
(deactivate-reporter (reporter principal))
```

### Reporters Only

```clarity
(submit-network-snapshot (total-txs uint) (active-wallets uint) (stx-price-usd-cents uint) (stacking-participants uint) (total-stx-stacked uint))
(track-contract (contract-principal principal) (label (string-ascii 64)) (category (string-ascii 32)))
(increment-contract-calls (contract-principal principal) (call-count uint))
(upsert-wallet-stats (wallet principal) (total-txs uint) (stx-stacked uint) (is-stacking bool))
```

### Read-Only (Public)

```clarity
(get-snapshot (snapshot-id uint))
(get-latest-snapshot)
(get-contract-stats (contract-principal principal))
(get-wallet-stats (wallet principal))
(get-reporter-info (reporter principal))
(get-global-stats)
(get-contract-by-id (contract-id uint))
```

---

## Error Codes

| Code | Constant | Meaning |
|------|----------|---------|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller is not permitted to perform this action |
| `u101` | `ERR-SNAPSHOT-NOT-FOUND` | Snapshot or contract ID does not exist |
| `u102` | `ERR-ALREADY-REGISTERED` | Reporter or contract is already registered |
| `u103` | `ERR-INVALID-INPUT` | Input validation failed (e.g. empty string, zero value) |
| `u104` | `ERR-REPORTER-NOT-FOUND` | Target reporter does not exist |

---

## Notes

- STX price is stored in **USD cents** as a `uint` to avoid floating point issues (e.g. `$1.23` → `123`)
- `total-stx-stacked` is stored in **micro-STX** (1 STX = 1,000,000 µSTX)
- Snapshot IDs are auto-incremented starting from `u1`
- `upsert-wallet-stats` accumulates `total-txs` on update but overwrites `stx-stacked` and `is-stacking` with the latest values


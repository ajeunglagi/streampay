# StreamPay — Payroll Streaming + Vesting on Aevum

Entry for the **Aevum Builder Challenge #1 (QDay)** on DoraHacks — track **Payroll and Vesting**.
Deadline: **11 Dec 2026 15:00 WIB**. Demo Day 15 Dec, winners 17 Dec.

**Live demo:** https://ajeunglagi.github.io/streampay/ (static frontend in `docs/`, connects to the deployed contracts on Aevum testnet — bring tQDAY for gas + tUSD8 from the faucet, see below).

## Deployed contracts (Aevum testnet, chain 44005) — 8 Dec 2026

| Contract | Address |
|---|---|
| PayeeRegistry | `0x8B9ab43DFBb7C3d81ef394BaCd04b069dc495ef6` |
| StreamPayroll | `0x94Bf91201be38b6f8679feBE46da1cE44197Eced` |
| MilestoneVesting | `0x211f90F0CF3c8c6C71844C88d62Fd13438eb95c8` |
| tUSD8 (existing) | `0x456569838f1d43009A91ebA4263147Afd7233483` |

Full deploy record (tx hashes, verification): `DEPLOY.md`.

Salary streaming in tUSD8 for human–agent teams: an employer funds a stream,
pay flows per second, the payee claims anytime. A Confirmation-of-Payee registry
blocks the first payment to a mistyped address, and milestone vesting releases
pay only when work is verified complete.

## Contracts (100% original, written for this hackathon)

| Contract | What it does |
|---|---|
| `src/PayeeRegistry.sol` | Confirmation of Payee: employer registers a payee name + address; a stream cannot start until the payee is confirmed. Revocable by the registrar. |
| `src/StreamPayroll.sol` | Per-second tUSD8 salary streams. Employer funds `rate * duration` up front; payee claims accrued funds anytime; employer can top up (extends the stream, whole multiples of the rate only, so no dust strands) or cancel (unaccrued funds return; accrued stays claimable). |
| `src/MilestoneVesting.sol` | Vesting released per milestone. Employer defines milestones (description + amount + deadline) and funds the plan in full; a designated verifier marks a milestone complete and its funds release at once. A missed deadline lets the employer refund that milestone. Late completion before a refund still counts. |

Token: **tUSD8** `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals) on Aevum testnet.

## Chain

- **Aevum testnet, chain 44005**, RPC `https://rpc-test.qday.info`, explorer `https://explorer-test.qday.info`.
- Chain 710001 / `https://aevum-rpc.qday.io` from the docs is unreachable — do not use it.
- Faucet: `https://faucet.qday.info` (tQDAY for gas).

## Build & test

```bash
forge install   # installs forge-std
forge build
forge test      # 51 tests: 8 registry + 22 payroll + 21 vesting
```

## Deploy (testnet)

```bash
# fund a throwaway TESTNET-ONLY key from the faucet first; never reuse a mainnet key
PRIVATE_KEY=<key> forge script script/Deploy.s.sol \
  --rpc-url https://rpc-test.qday.info --broadcast
```

Deployed addresses + tx hashes: see `DEPLOY.md`.

## Repo layout

- `src/` — the three contracts + minimal `IERC20` interface
- `test/` — forge test suites + `MockToken.sol` (6-decimal tUSD8 mock, tests only)
- `script/` — Foundry deploy script
- `docs/` — static live demo frontend (GitHub Pages serves this folder)
- `DEPLOY.md` — testnet deployment record

## License

MIT.

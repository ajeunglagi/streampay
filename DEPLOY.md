# Deploy record — StreamPay (Aevum Builder Challenge #1)

## Status: ✅ DEPLOYED 8 Dec 2026 ~11:02 WIB (faucet retry #5 succeeded 10:58 WIB)

- Faucet: Discord #faucet /faucet, 8 Dec 10:58 WIB — bot sent **1 tQDAY + 5 tUSD8** to the deployer (after 4 "out of funds" failures 5–7 Dec). Faucet txs: tQDAY https://explorer-test.qday.info/tx/0x8213840e3f29e6bd0902cc4c6e510ee3d42a0ffd88dcf3a39ad7bc27ee61f4b · tUSD8 https://explorer-test.qday.info/tx/0xcaeda835710d99bbdc3f1a3784e5fd65189469b61eda6caf69bc9a7ed1246c0
- Balance verified on-chain before deploy: 1 tQDAY (1e18 wei) + 5 tUSD8 (5e6). Gas cost negligible (~4e-11 tQDAY); deployer still holds ~1 tQDAY after deploy.
- Deploy txs (chain 44005, broadcast run saved in `broadcast/Deploy.s.sol/44005/run-latest.json`):

| Contract | Address | Deploy tx |
|---|---|---|
| PayeeRegistry | `0x8B9ab43DFBb7C3d81ef394BaCd04b069dc495ef6` | https://explorer-test.qday.info/tx/0xb698c82b9b61b2c09c344c4a8c37e1c451cfa6fda5e6ac2a26c0e631ecabbdd3 |
| StreamPayroll | `0x94Bf91201be38b6f8679feBE46da1cE44197Eced` | https://explorer-test.qday.info/tx/0x1e71e19cadad10e1821e557d00a5e6a611e96509c1e954ca1794b7b42a17b0ed |
| MilestoneVesting | `0x211f90F0CF3c8c6C71844C88d62Fd13438eb95c8` | https://explorer-test.qday.info/tx/0xeb504bde09172def10ac6fa8b068df90ed36a53d919a3f814bfda05e36276009 |
| tUSD8 (existing) | `0x456569838f1d43009A91ebA4263147Afd7233483` | — |

- Verified 8 Dec 11:0x WIB via `cast code`: all three addresses hold code (3283 / 6437 / 8163 bytes).

## Still to do before the 11 Dec 15:00 WIB deadline
- ✅ Live demo app: static frontend in `docs/` (built 8 Dec, verified: `node --check`, local serve, cast read-only calls match deployed contracts) — **live at https://ajeunglagi.github.io/streampay/** (GitHub Pages, source `/docs` on `main`).
- ✅ Public GitHub repo: https://github.com/ajeunglagi/streampay (pushed 8 Dec, commit 89759cf).
- Demo video (mandatory for submission) + DoraHacks submission form. Video upload to YouTube/Loom likely needs Ayah.

## Verified chain facts (5 Dec 2026, cast probes)
- `cast chain-id --rpc-url https://rpc-test.qday.info` → **44005**
- `cast call 0x456569838f1d43009A91ebA4263147Afd7233483 "name()(string)"` → **"tUSD8"**
- `cast call 0x456569838f1d43009A91ebA4263147Afd7233483 "decimals()(uint8)"` → **6**
- Chain 710001 / `https://aevum-rpc.qday.io` is unreachable — do not use.

## Deployer (fresh throwaway TESTNET-ONLY key, created 5 Dec 2026)
- Address: `0x5D54dd319a4307FC0F0e1Ac5Bb46e9CcE1354F97`
- Balance: **0 tQDAY** (unfunded)
- Private key: stored ONLY in this folder's `.env` (mode 600, gitignored). Never printed, never committed, never reused from any other project.

## Faucet findings (https://faucet.qday.info, read 5 Dec 2026)
- 5 tQDAY per claim, once every 24 hours per recipient address.
- No gas needed to claim (faucet sends the tx).
- **Bot check required** ("after a quick bot check") — a human step.
- **Mainnet-balance gate: the RECIPIENT must hold ~0.0001 ETH, or 1 USDT, or 1 USDC on Ethereum mainnet.** This is an anti-abuse rule, so a fresh throwaway address cannot claim — the faucet is designed to refuse throwaways.

## Blocker (exact)
The throwaway deployer cannot claim from the faucet: (1) the faucet requires a bot check a human must pass, and (2) the recipient must already hold mainnet funds, which a fresh testnet-only key does not. No faucet bypass was attempted.

## To unblock (human steps)
1. Ayah (or parent agent via browser): open https://faucet.qday.info, connect a wallet that holds ≥0.0001 ETH / 1 USDT / 1 USDC on Ethereum mainnet, pass the bot check, claim 5 tQDAY to that wallet.
2. Send ~1–2 tQDAY from that wallet to the deployer address above (enough for 3 contract deploys).
3. Then run, from `~/workspace/aevum-payroll-streaming/`:
   ```bash
   export PATH="$HOME/.venvs/audit/bin:$HOME/.foundry/bin:$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
   set -a; source .env; set +a
   forge script script/Deploy.s.sol --rpc-url https://rpc-test.qday.info --broadcast
   ```
4. Verify with `cast code <address> --rpc-url https://rpc-test.qday.info` (must be non-empty) and record addresses + tx hashes here.

## Contracts to deploy
- `PayeeRegistry` (no constructor args)
- `StreamPayroll` (tUSD8 `0x456569838f1d43009A91ebA4263147Afd7233483`, PayeeRegistry address)
- `MilestoneVesting` (tUSD8 `0x456569838f1d43009A91ebA4263147Afd7233483`)

## Local verification (5 Dec 2026)
- `forge build` — pass, 0 errors.
- `forge test` — **51 passed, 0 failed** (PayeeRegistry 8, StreamPayroll 22, MilestoneVesting 21).

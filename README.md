# neat

> An AMM that sets its swap fee **last**, on every trade. Before each swap it checks what the best competing venue would give for *that exact trade* and prices its own fee just under it. Traders always get the best execution; LPs keep the most fee the market allows instead of leaving money on the table with a flat rate.

**Best price. Served neat.** The fee fills up to the line where you still beat the best venue, then stops.

Built for **ETHGlobal Mumbai**. One fee engine, three integrations:

| Surface | What it is | Prize track | Doc |
|---|---|---|---|
| **1inch SwapVM opcode** (core) | Extruction target that computes the competitive fee inside a SwapVM program on Aqua liquidity. Shipped to the live Aqua registry and swapped through the deployed `AquaSwapVMRouter` on a mainnet fork (`npm run aqua:fork`) | 1inch — Aqua | [docs/04-swapvm-opcode.md](docs/04-swapvm-opcode.md) |
| **Uniswap v4 fee-last (Base)** | Signed exclusive fee hook + AXIS/USDC pool; fee set after rival quotes | Uniswap | [packages/fee-last](packages/fee-last/README.md) · [Arbitrum Sepolia dry run](packages/fee-last/README.md#arbitrum-sepolia-dry-run) · [docs site guide](apps/docs/content/docs/guides/uniswap.mdx) |
| **Private & competitive quoting** | Every app read goes through Anon-RPC, so the RPC never sees who asked for which pair or size. Swaps can go out as one atomic EIP-8141 frame tx to the alt mempool, where `minOut` makes a front-run revert the whole batch (the alt mempool itself is public) | Ethereum Foundation | [docs/05-ef-private-quoting.md](docs/05-ef-private-quoting.md) |
| **Chainlink CRE workflow** | Off-chain workflow that quotes competing venues and writes a signed quote curve on-chain | Chainlink CRE | [docs/06-chainlink-cre.md](docs/06-chainlink-cre.md) |

Inspired by PropellerHeads' Fynd AMM. **All code in this repo is written fresh during the hackathon**; nothing is copied from Fynd.

## Run it

Node ≥ 20.12 and [Foundry](https://book.getfoundry.sh/) for the contracts. Every package installs on its own (no workspace).

| What | Commands |
|---|---|
| App (Sepolia quote, market, dashboard) | `cd frontend && npm install && npm run dev` → http://localhost:3000 |
| Fee math and contracts | `cd packages/fee-core && forge test` (same in `oracle`, `swapvm-opcode`, `v4-hook`) |
| 1inch Aqua swap (mainnet fork, real router) | `cd packages/swapvm-opcode && npm run aqua:fork` (tx hashes + Transfer events); `npm run test:fork` for the assertions |
| Base fee-last hook, router, and AXIS pool | `cd packages/fee-last && forge test` |
| Integrator SDK | `cd packages/sdk && npm install && npm test`; usage in [packages/sdk/README.md](packages/sdk/README.md) |
| SDK docs site | `cd apps/docs && npm install && npm run dev -- -p 3001` → http://localhost:3001 (the app uses 3000); see [apps/docs/README.md](apps/docs/README.md) |
| EIP-8141 frame swap (devnet, chain 1337) | `cd packages/private-quoting && npm install && npm run quote:sdk -- 10`; full flow in [its README](packages/private-quoting/README.md) |
| CRE workflow (local simulate) | `cd packages/cre-workflow && npm install && npm run simulate:local` |
| CRE workflow (CRE CLI) | `cd packages/cre-workflow && cre workflow simulate ./workflow -T sepolia-settings` (add `--broadcast` to write to Sepolia; `BROADCAST=1 npm run cre:watch` to repeat) |

Deployed addresses: [deployments/sepolia.json](deployments/sepolia.json), [deployments/base.json](deployments/base.json), and [packages/private-quoting/web/public/deployment.json](packages/private-quoting/web/public/deployment.json).

## CROPS

- **Censorship resistant.** Swaps can go out as EIP-8141 frame transactions to the alt mempool. The pool and the v4 hook have no owner and no allowlist, so anyone can trade. The price inputs do have owners: `VenueReader` (which venues count) and `QuoteOracle` (which CRE forwarder may write). An owner who reports a false `bestOut` can make the devnet pool refuse trades (`CannotBeatVenue`), but cannot move anyone's funds.
- **Open source.** MIT ([LICENSE](LICENSE)), everything is in this repo. Exception: `packages/swapvm-opcode` depends on 1inch's `@1inch/aqua-sdk` and SwapVM, which are source-available (Degensoft licenses), not FOSS.
- **Private.** Every app read goes through Anon-RPC by default (Nox mixnet, with Nym and Tor as fallbacks, `frontend/lib/rpc.ts`): Sepolia quotes and balances, the mainnet competitor prices (`frontend/lib/mainnet.ts`) and the Base AXIS pool (`frontend/lib/base-axis.ts`). So no RPC learns who asked for which pair or size. If every network is down, reads fail instead of falling back; only an explicit click switches to direct reads. Not anonymized: the one read of each Anon-RPC network's specifier contract at startup, and your wallet's own RPC once you connect and send. The alt mempool is public, so a submitted swap is visible before inclusion.
- **Secure.** A swap reverts instead of filling worse: `minOut` defaults to the quote, `deadline` to 10 minutes, and the pool rechecks the competitor price in the same transaction. Approve and swap are one atomic frame batch, so a revert rolls both back. Fee math lives in one library (`packages/fee-core`) with fuzz tests for "trader output ≥ best venue". The client has no trackers or analytics.

## Mentor feedback and the path we are locking

The fee engine already works. A real frame swap on our EIP-8141 devnet beat the best venue: [tx `0xf0e1…bd59`](https://eip8141.arnabbhowmik.in/tx/0xf0e13955a14b649507a9d06a611ac13df1b4e6ac5365c95aaa6d626a9b81bd59) paid **29512.45** against a competitor quote of **29500**. The competitor price on that trade came from `MockQuoteOracle`. Sepolia now reads Uniswap v3 inside the quote, and the devnet pool reverts when it cannot beat the live price. The fee math is unchanged.

### What we use

1. **Not the 1inch API for prices.** An HTTP quote is too slow and adds delay inside the trade. The pool reads competitor prices **on-chain, in the same transaction**. 1inch stays as the Aqua / SwapVM track: the place our opcode runs, not the price source.
2. **Uniswap v4 for prices.** [Uniswap/hooklist](https://github.com/Uniswap/hooklist) is a list of known hooks, not a live price feed. We use it as a reference for which hooks exist. The fast path is reading v4 pool state through `StateView` / the v4 `Quoter`, plus a Uniswap v3 pool when one exists. Whichever pays more becomes `bestOut`. Chainlink CRE stays a slower fallback reference curve, not the hot path.
3. **Mempool “future” price is off-chain only.** `scripts/mempool-preview.mjs` finds same-direction pending WETH→USDC (or `--inject`), estimates the venue after they land (`quote(pending+ours) − quote(pending)`), and recomputes our fee with fee-core math. Not wired into on-chain swaps.
4. **Slippage is a revert, not a loss we eat.** Every swap carries `minOut` and a deadline. At execution the pool rechecks `bestOut` live and reverts if it cannot beat that price, or if output would fall below `minOut`. If the market moved too far, the trade does not happen. The user loses gas, not inventory. The fee discount is also capped so we never pay out below cost.

### Where the code is now

| Piece | State |
|---|---|
| Fee math (`packages/fee-core`) | Done. One formula, used by every surface. |
| Sepolia oracle + Extruction | Deployed and verified. Curve updates and `previewFeePips` work. No fillable pool on Sepolia yet. |
| EIP-8141 frame swap (`packages/private-quoting`) | Working prototype. The tx above filled against the **mock** oracle. |
| Client SDK + Sepolia dashboard | `packages/sdk`, `apps/demo` (quote view). |
| CRE aggregator | `cre workflow simulate --broadcast` writes WETH⇄USDC curves to Sepolia `QuoteOracle` through Chainlink's mock forwarder, after checking every quote against Chainlink ETH/USD. No swap path reads `QuoteOracle` yet (task C3). Live DON deploy is optional. See [docs/06](docs/06-chainlink-cre.md). |
| Real Uniswap reads inside the swap | **Sepolia v3 pools, live.** `VenueReader` `0x95B96FeE7EBfDfdCaa400B28EFb0D008cCeA7c8F` reads the four WETH/USDC fee tiers from pool storage. `TradePreview` `0x318589f99F1b560230340C20e2649751B4be098F` runs that quote through fee-core. v4 hook `0x37D80e8d8cdf01f43362B73ca58Dfb20284F0080` is initialized on a dynamic-fee WETH/USDC pool. The 8141 devnet still falls back to `MockQuoteOracle`. |
| Base fee-last pool (`packages/fee-last`) | **Live on Base.** Hook `0x8efBdAed7Da3dB6250d4cD66b47aF20596C9aAC4`, router `0xE1275AbA5f2215B03CC389B6E594AC8b078Aef07`, and an AXIS/USDC pool at fee 0. The depositing wallet withdraws through `0x93F95e100dcd0BeaB52457EF11A5C8A14F044dE4`. Addresses are in [deployments/base.json](deployments/base.json). |

### Locked plan

1. **VenueReader.** Reads Uniswap v3 pool state on-chain and returns `bestOut`. `MockQuoteOracle` stays the fallback for the EIP-8141 devnet, which has no Uniswap. Deployed on Sepolia in [tx `0x0e51…9e0f`](https://sepolia.etherscan.io/tx/0x0e517d570e9d20919f1c084c1403023fe10b8d1ec2b6e072025ee6a6d85b9e0f). Pools registered in [tx `0xda36…894f`](https://sepolia.etherscan.io/tx/0xda36c4392b3a8e6496b17b4bb632e6c5a895e56371ca04ceaebfcc72331c894f).
2. **Slippage revert.** `swap(tokenIn, amountIn, minOut, deadline)` reverts on `Expired`, `CannotBeatVenue`, or `InsufficientOutput`. A 3-arg `swap` still works and uses `block.timestamp` as the deadline. Covered by `DevnetCompetitivePool` tests, including a price move that reverts.
3. **Sepolia price proof.** For 0.1 WETH the reader returned **2,617.147135 USDC**, the same integer as Uniswap's QuoterV2 on the best WETH/USDC tier. `TradePreview` (demo inventory 1000 WETH / 27,000,000 USDC) pays **2,672.735399 USDC** at the 1% fee cap, so we win. Deployed in [tx `0x2414…acf2`](https://sepolia.etherscan.io/tx/0x241440c575f279ee603492a5af68ff8d4e222ef4ec6b02f4141da28425c3acf2). The 8141 frame proof uses our self-hosted node at `https://eip8141-rpc.arnabbhowmik.in/rpc` (chain 1337, explorer https://eip8141.arnabbhowmik.in/). Frame txs are `eth_sendFrameTransaction`. The v4 hook reads `StateView` for the dynamic-fee pool initialized in [tx `0x0e55…7293`](https://sepolia.etherscan.io/tx/0x0e55ba23a95f1d58b16ba0bbe59e976bcc3e91037753e3eb64bd323145a47293).
4. **CLI.** `node scripts/show-winner.mjs <TradePreview> [amountEth]` prints competitor output, our output, and the winner. `node scripts/mempool-preview.mjs [TradePreview] [amountEth] [--inject 5]` is the mempool future-price demo: same-direction pending WETH→USDC (live txpool when the RPC exposes it, or `--inject`), then `CompetitiveFee.compute` against the post-pending venue marginal. Off-chain only.

## Documentation map

1. [Concept & positioning](docs/01-concept.md) — the problem, the idea, why it's interesting
2. [Fee algorithm](docs/02-fee-algorithm.md) — the shared math every surface implements
3. [System architecture](docs/03-architecture.md) — components, data flow, repo layout
4. [SwapVM opcode (Aqua track)](docs/04-swapvm-opcode.md)
5. [Private & competitive quoting (EF track)](docs/05-ef-private-quoting.md)
6. [Chainlink CRE workflow](docs/06-chainlink-cre.md)
7. [Prize strategy & build plan](docs/07-prize-strategy-and-plan.md)
8. [Risks & open questions](docs/08-risks-and-open-questions.md)
9. [Team assignments](docs/09-team-assignments.md) — who owns what (Arnab, Soham, Saish, Ishika)
10. [Live tasklist](docs/10-tasklist.md)
11. Public docs site (`apps/docs`): [Uniswap v4 on Base](apps/docs/content/docs/guides/uniswap.mdx) + [networks](apps/docs/content/docs/reference/networks.mdx) (fee-last hook, AXIS/USDC addresses)

## Agent files

- [`CLAUDE.md`](CLAUDE.md) / [`AGENTS.md`](AGENTS.md) — shared context and rules for any coding agent working in this repo
- [`.claude/agents/`](.claude/agents/) — one specialist subagent per workstream:
  - `fee-math` — the shared fee library and its tests (source of truth)
  - `swapvm-aqua` — 1inch SwapVM opcode + Aqua integration
  - `private-quoting` — EF track: Anon-RPC quotes, Frame mempool submission (the sandwich comparison was dropped; the alt mempool is public)
  - `cre-oracle` — Chainlink CRE workflow + on-chain quote oracle
  - `demo-integration` — demo scripts, frontend, mock venues, pitch

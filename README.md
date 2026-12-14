# KARAT

**A free, non-custodial token toolkit for BNB Smart Chain.**

KARAT lets anyone deploy an ERC-20 token in a single transaction, browse a template gallery,
and read an on-chain risk report for any BSC token — **without connecting a wallet or signing anything**
for the read-only parts.

Live app: **https://www.karat001.com**
Mobile (H5): **https://www.karat001.com/sim/**

---

## What it does

### 1. Token deployment (free)

Deploy an ERC-20 on BNB Smart Chain from a mobile or desktop browser. The wizard walks through
name, symbol, supply, decimals, and optional modules (trading tax, token lock, buyback).
All four deployment tiers are **currently free** — you only pay the BSC gas fee.

### 2. Template gallery

A curated set of token templates (voting, crowdfund, lottery-style reward pool, order book desk, …)
with source code available before you deploy. Templates are free; source snapshots are stored and can be
verified after deployment.

### 3. Token risk report (read-only)

Paste any BSC token address and get a report built from **GoPlus Token Security API + on-chain reads**:
owner privileges (mintable / pausable / blacklist), buy and sell tax, holder concentration, liquidity,
honeypot status, and a set of explanatory notes. The report is generated **without a wallet connection
and without any signature**.

> Risk reports are automated readings of public chain data — they are **not audits and not investment advice**.
> They can be incomplete, delayed, or invalidated later by the token owner.

### 4. Crowdfund plaza (read-only browsing)

A list of community crowdfunds that were reported to the platform index, sorted by deadline rather than by
popularity. Every card is labelled **unreviewed**; nothing on the plaza is an endorsement. Contributions are
signed in the user's own wallet and settle through the crowdfund contract, not through us.

### 5. Swap (PancakeSwap V2 / V3)

The mobile app quotes both PancakeSwap V2 and V3 for a pair, shows the better route with the price impact,
and executes it from the user's wallet through a fixed service-fee contract. Desktop additionally offers an
optional 0x aggregator route.

---

## What it is not

- **Not a broker, exchange, custodian, or investment adviser.** KARAT never holds your assets.
- **Not a wallet.** There is no KARAT-managed custody of user funds on the hosted site.
- **Not an audit service.** The risk report is a reading of public data, not a security guarantee.
- Dividend claiming and the token-template gallery are **desktop-client-only** features and are **not** part of the H5 app.
  Swap and the read-only crowdfund plaza **are** available in H5.
- **Not charging a referral commission.** The token template keeps two split constants
  (`CREATOR_BPS_OF_PLATFORM`, `REFERRER_BPS_OF_PLATFORM`) for a possible future programme, but the
  platform tax they are a percentage of is `0`, so both evaluate to `0`. There is no referral UI, no
  referral payout, and no setter: the value is compiled into each token and cannot be changed afterwards.

---

## Live contracts (BNB Smart Chain, chainId 56)

| Contract | Address |
|---|---|
| Token factory (fee tier price; currently `0`) | `0x450260dcf91fcddfd0be94ff06141942353e432f` |
| Swap service-fee router (0.10% on swaps) | `0x21Fa024299C58a16B718cDE3406d92C8aB89fa98` |
| Crowdfund factory (creates v3 crowdfunds) | `0x42639cf370b9184e862bb6879ff16697a75f0f5f` |
| Platform fee wallet | `0x14d6FcF3338E6656e753B3409d0f113D226005Bb` |

Fee tiers are read from the factory on-chain. At the time of writing all deployment tiers have a price of `0`.
Source verification on BscScan is free.

---

## Repository layout

```
contracts/
  TokenMetadataRegistry.sol   EIP-712 signed token metadata registry (avatar CID + description)
docs/
  ARCHITECTURE.md             How the client, chain layer, and generators fit together
  SECURITY.md                 Threat model, key handling, and what the app never does
```

Additional contracts (token templates, tax module, lock, lottery pool) are compiled at runtime from
versioned sources inside the app and are verified on BscScan after deployment. This repository publishes
the registry contract as a concrete, readable example of the on-chain code style.

---

## Tech notes

- Client: Electron + React + TypeScript, with a mobile-first H5 build of the same UI.
- Chain layer: `viem`, isolated from the UI layer (no UI module imports the chain library directly).
- Contract compilation: `solc` runs in the main process only, never in the renderer.
- No analytics, no third-party scripts, no cookies on the hosted site.

---

## Build (from source)

```bash
pnpm install
pnpm typecheck
pnpm test
pnpm build
```

---

## Disclaimer

The software is provided **"as is"**, without warranty of any kind. You are solely responsible for the tokens
you deploy, their parameters, and any claims you make about them. On-chain actions are irreversible.
Nothing in this repository or in the app constitutes financial, legal, or tax advice.

See [docs/SECURITY.md](docs/SECURITY.md) for the security model.

## License

MIT — see [LICENSE](LICENSE).

## Contact

support@karat001.com

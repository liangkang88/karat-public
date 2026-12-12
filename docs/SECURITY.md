# Security model

What KARAT does, what it refuses to do, and where the trust boundaries are.

## Summary

KARAT is a **non-custodial** toolkit. It builds transactions and displays on-chain data;
it does not hold funds, cannot move user assets, and does not require a wallet for read-only features.

## What the app never does

- Never asks for a seed phrase or private key on the hosted site.
- Never holds user funds.
- Never signs on the user's behalf — every transaction is signed in the user's own wallet.
- Never sends private keys, signatures, or wallet material to any server.
- The hosted site has no cookies, no analytics, and no third-party scripts.

## Wallet handling

| Context | Behaviour |
|---|---|
| Hosted H5 | Uses the wallet injected by the browser/wallet app. No key material ever reaches the page. |
| Desktop **user** build | Uses the user's own wallet. Signing happens in that wallet. |
| Desktop **developer** build | Additionally offers a local hot wallet for testing. It lives in OS secure storage, is marked developer-only, and is compiled out of the user build with a build-time assertion that fails if it leaks. |

## What stays on the device

Deployment records, source snapshots, custom templates, verification/market caches, and (developer builds only)
a local wallet database are stored **on the device** (IndexedDB / localStorage / sessionStorage, or OS secure
storage for wallet material). Clearing site data deletes them and they cannot be restored by us.

## Upstream dependencies

| Dependency | Purpose | Failure mode handled |
|---|---|---|
| BSC public RPC | chain reads, transaction submission | multiple endpoints; the build asserts against RPC hosts observed to be unreliable |
| GoPlus Token Security API | part of the risk report | missing fields are surfaced as "missing N data item(s)", never defaulted to safe |
| BscScan API | source verification status | optional; absent data is shown as unknown |

Risk reports combine these sources. **A report is a reading of public data, not an audit** — an absent
warning is not proof of safety.

## Reporting a vulnerability

Email **support@karat001.com** with steps to reproduce. Please do not open a public issue for
security-sensitive reports.

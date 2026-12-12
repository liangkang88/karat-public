# Architecture

High-level shape of the KARAT client. This file describes structure only — it intentionally omits
internal endpoints, deployment credentials, and any operational configuration.

## Layers

```
l0-config      fee policy, chain constants, feature flags (single source of truth)
l1-domain      pure domain logic (validation, token scan result model, fee math)
l2-generate    contract source assembly + solc compilation + artifact handling
l3-chain       all chain access (viem): reads, quotes, transaction building
l4-*           services (records, IPFS, upstream APIs)
l6-ui          React components; talks to l3-chain through typed services only
electron/      main process: window lifecycle, IPC, secure local storage, solc
```

**Rule:** the UI layer never imports the chain library directly. Every chain read goes through
`l3-chain`, which keeps signing surfaces and RPC endpoints out of the renderer.

## Deployment path

1. The wizard collects name, symbol, supply, decimals, and optional modules.
2. `l2-generate` assembles the exact Solidity source for the selected template and compiles it with a
   pinned `solc` version **in the main process**.
3. The renderer receives only the resulting ABI and bytecode, then asks the user's wallet to sign the
   deployment transaction.
4. The compiled source and its hash are stored (and can be exported) so the deployed contract can be
   verified on BscScan afterwards. Source export lives behind a single, guarded entry point.

## Risk report path

1. Address is validated and normalised.
2. GoPlus Token Security API is queried; the response is normalised into a typed model.
3. On-chain reads fill the gaps the API does not cover (tax simulation inputs, holder concentration
   window, supply consistency).
4. Missing data is surfaced explicitly in the UI ("this report is missing N data item(s)") rather than
   silently treated as safe.

## Client modes

| Mode | Wallet | Signing | Notes |
|---|---|---|---|
| Hosted H5 | user's injected wallet | user signs in their wallet | read-only features need no wallet |
| Desktop (Windows) | user's wallet, or an optional local dev wallet in developer builds | user signs; the developer-only local wallet lives in OS secure storage | never part of the user build |
| Local devnet | local fork | local | developer builds only |

## Build flavours

Two builds are produced from one codebase:

- **user** — what ships to end users; developer panels, dev-only panels, and local-wallet tooling are
  compiled out and additionally asserted against in CI (`assert-user-build`).
- **dev** — internal build with developer tooling enabled.

A build-assertion script runs against the user artifact and fails the build if developer-only markers,
runtime fee-changing paths, or API keys appear in the renderer bundle.

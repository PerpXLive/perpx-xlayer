# PerpX contracts

**Unaudited prototype.**

Private run on X Layer mainnet (chain 196), for the guardian wallet only:

- QuantumLock `0x14e04de78928641e13b384c6f292704fec8596e5`
- PerpXEngine `0x901e60a6c72d25c30879c00a8f94044179532d59`
- PerpXHook `0xbf4805515812b4bfb81e5c277d0c4dba2d92a0c0` (no Uniswap pool opened yet)

| Contract | Job |
| --- | --- |
| `PriceHistory` | Copies every Chainlink round in order and answers lowest and highest price lookups cheaply |
| `PerpXEngine` | One market and its pool: orders, trimming, fees, limits, deposits and withdrawals |
| `QuantumLock` | Holds money that leaves only with a hash-based one-time signature. Signed by `lock.js` |
| `PerpXHook` | Uniswap v4 hook: a fee that rises with the crowd, and a measurement after each swap |

Orders fill at the first round after them, so nobody trades on a price they already know. The engine never uses the swap price, so a large swap cannot move a position. If the feed stays silent for three days, closes pay at the last recorded price. The guardian can stop new positions and nothing else.

## The quantum lock

An account sets a key once. After that the engine pays it only into the lock, and its pool shares can't be sent elsewhere. Each withdrawal signs the chain, lock, owner, recipient, amount, count and next key, so a signature works once and for one thing. Taking money out costs about 190,000 gas.

- It covers money in the lock. Money in an ordinary wallet, and X Layer itself, still rely on ordinary signatures.
- Someone with the wallet's ordinary key can still close its trades early or open bad ones. The payouts go to the lock.
- **Never sign two different withdrawals with one key.** If one doesn't go through, send the same one again.
- A lost key can't be replaced, and the money stays locked.

`node test/vectors.mjs` rewrites the signatures that the tests check.

## Test

```bash
cd contracts
npm install
npx forge test
XLAYER_RPC=https://rpc.xlayer.tech npx forge test --match-contract ForkTest   # real Uniswap v4 and Chainlink
```

## Check the mainnet contracts

```bash
npx forge build
node script/verify.mjs   # needs Node 18 or later
```

It confirms that the three contracts on X Layer came from this code, with these settings.

## Deploy to X Layer testnet

Use a new wallet that has never held real money, with a little test OKB. The script stops on any chain except testnet and a local one.

```bash
npx cast wallet import perpx-test --interactive      # asks for the key and stores it encrypted
npx forge script script/DeployTestnet.s.sol --rpc-url https://testrpc.xlayer.tech --account perpx-test --broadcast
```

Testnet has no Uniswap v4 and no Chainlink feeds, so the script deploys its own Uniswap v4, test tokens and a test feed. Only the deploying wallet can post prices to that feed.

## Known limits

- Leaving the pool while trades are open pays less than the shares are worth. The difference stays with the remaining members.
- Orders can wait a long time in a quiet market. An unfilled open can be cancelled; a close cannot.
- Each engine has one market and one pool.
- There is no check for X Layer's sequencer being down.

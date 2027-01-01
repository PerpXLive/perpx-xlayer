# PerpX on X Layer

Website: [perpx.live](https://perpx.live)

A perp exchange where a losing position shrinks instead of being liquidated, and one position can be long and short at once.

**Status: prototype, not audited. A private run is on X Layer mainnet, and only the PerpX wallet can use it. Addresses are in [`contracts/`](contracts/README.md).**

| Folder | Contents |
| --- | --- |
| `index.html`, `style.css`, `*.js` | Website and play-money exchange on live prices. No build step. |
| `deploy/`, `fly.toml` | The web server, which also relays OKX's public prices under `/okx/`. |
| [`contracts/`](contracts/README.md) | The engine, the quantum lock, the Uniswap v4 hook, tests, and the deploy and check scripts |
| `launch.html`, `launch.js`, `launch.json` | The page that put the contracts on X Layer from a wallet. Not on the website. |
| [`sim/`](sim/README.md) | How the fees were chosen, using real Chainlink prices from X Layer |

## How it works

- **Trimming.** At each new worst price, a position is cut so its leverage is never above where it started. Its value depends only on the entry price, the worst price since, and the price now, so nothing loops over positions and there is no liquidation.
- **Both.** Half the margin goes long and half goes short. The losing half shrinks and the winning half keeps its size.
- **The quantum hook.** Each swap in the Uniswap v4 pool makes the engine record the latest Chainlink rounds. No quantum computer is involved.
- **The quantum lock.** Once an account sets a key, its payouts go into a lock that opens only with a one-time signature made from hashes (Winternitz). Ordinary wallet keys could be worked out by a large enough quantum computer; these aren't known to be.
- **Imbalance.** `|longs - shorts| / total`. It sets the extra daily fee on the heavier side, and the hook's fee on swaps that follow the crowd.
- **Paying winners.** The most a position can be paid (5x its margin) is locked when it is ordered.

## Before anyone else's money

1. An outside audit.
2. A fairer way to leave the pool. Today, leaving while trades are open pays as if every one of them wins the most it can, so pool members should wait until few are open.
3. Faster prices. The Chainlink feeds move in steps of about 0.5%, so orders can wait minutes or hours.
4. Legal advice on which countries allow this, and a trademark check on the name.

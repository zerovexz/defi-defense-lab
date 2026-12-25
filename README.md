# defi-defense-lab

[![ci](https://github.com/zerovexz/defi-defense-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/zerovexz/defi-defense-lab/actions/workflows/ci.yml)

Three real DeFi vulnerability classes, each as a matched pair of contracts -
one with the bug, one fixed - exercised by Foundry tests that actually run
the exploit against the broken one and confirm the fix holds against the
identical attack.

This isn't a vulnerability list or a writeup. Every claim below is backed by
`forge test` passing in this repo, right now, at the commit you're reading -
not by anyone having said so.

```
12 tests passed, 0 failed (3 test suites)
```

## Why this exists

Most "DeFi security" portfolios are either a CTF writeup (someone else's bug,
someone else's fix) or a plain audit report (text, no running code). This
repo is neither: every bug is reproduced from scratch against contracts
written for this repo, every fix is a real code change that the exploit test
then fails against, and the mock AMM / flash-loan provider / ERC20 underneath
all three case studies are shared, so the attacks aren't toy-shaped around a
single contract.

## The three case studies

### 1. Reentrancy - classic ETH vault

| | |
|---|---|
| Vulnerable | [`src/vulnerable/VulnerableVault.sol`](src/vulnerable/VulnerableVault.sol) - pays ETH out via `.call` *before* zeroing the depositor's balance. |
| Secure | [`src/secure/SecureVault.sol`](src/secure/SecureVault.sol) - checks-effects-interactions (balance zeroed first) **plus** a reentrancy guard as defense in depth, so the fix doesn't depend on every future function remembering CEI. |
| Proof | [`test/ReentrancyExploit.t.sol`](test/ReentrancyExploit.t.sol) |

Three honest depositors put in 1 ETH each. [`ReentrancyAttacker`](test/helpers/ReentrancyAttacker.sol)
deposits its own 1 ETH, then re-enters `withdraw()` from its `receive()` hook
on every incoming payment. Against the vulnerable vault it walks away with
4 ETH - its own deposit plus all three honest depositors' funds, vault
balance left at zero. Against the secure vault the *entire attack
transaction reverts* (as `TransferFailed` - the reentrancy guard's own
`ReentrantCall` revert fires one call frame deeper, inside the attacker's
`receive()`, and gets reported as a failed low-level `.call` rather than
bubbling up directly; either way nothing moves). Honest, non-malicious users
can still deposit and withdraw their own funds normally on the secure vault.

### 2. Oracle manipulation - flash loan pumps the price, then borrows against it

| | |
|---|---|
| Vulnerable | [`src/vulnerable/VulnerableLendingPool.sol`](src/vulnerable/VulnerableLendingPool.sol) - values posted collateral off a single, live spot-price read from the AMM pair. |
| Secure | [`src/secure/SecureLendingPool.sol`](src/secure/SecureLendingPool.sol) - requires a TWAP computed from two recorded observations at least 30 minutes apart, **and** rejects the borrow if the current spot price deviates more than 10% from that TWAP. |
| Proof | [`test/OracleManipulation.t.sol`](test/OracleManipulation.t.sol) |

[`OracleAttacker`](test/helpers/OracleAttacker.sol) needs no capital of its
own. In one transaction it: flash-borrows 2,000,000 USDX, dumps all of it
into the pool (collateral's spot price goes from 10 to about 89.8 USDX, a
~9x pump against a pool with 100,000/1,000,000 starting reserves), deposits
every bit of collateral it just bought, borrows against that inflated
valuation, and repays the flash loan out of the proceeds. Against the
vulnerable pool this nets a clean profit and the amount borrowed is more
than 5x what the exact same collateral was worth *before* the pump. Against
the secure pool, the identical attack reverts in two different ways depending
on the pool's state: no price history recorded yet (`InsufficientPriceHistory`),
or a deviation check that rejects it even when a stale TWAP already exists
(`PriceDeviationTooHigh`) - and a legitimate borrower who deposits real
collateral and waits for two real observations 30+ minutes apart still
borrows normally, at the real price.

### 3. Access control - front-runnable initializer

| | |
|---|---|
| Vulnerable | [`src/vulnerable/VulnerableTreasury.sol`](src/vulnerable/VulnerableTreasury.sol) - a plain external `initialize(address)`, no guard, callable by anyone, any number of times. |
| Secure | [`src/secure/SecureTreasury.sol`](src/secure/SecureTreasury.sol) - ownership is set the moment the constructor runs, so there is no window between deployment and initialization for anyone to front-run. The external `initialize()` stays, for proxy-pattern compatibility, but can never succeed once the constructor has already run. |
| Proof | [`test/AccessControlExploit.t.sol`](test/AccessControlExploit.t.sol) |

An attacker's `initialize(attacker)` call lands before the deployer's own -
or just gets called a second time, with no guard stopping it - handing over
ownership and the ability to `sweep()` the entire treasury. The secure
version can't be initialized or swept by anyone but the address passed to
its constructor.

## Running it

Needs [Foundry](https://getfoundry.sh/). On Windows, that means WSL (Foundry
doesn't support native Windows); from WSL or any Linux/macOS shell:

```bash
git clone --recurse-submodules https://github.com/zerovexz/defi-defense-lab.git
cd defi-defense-lab
forge build
forge test -vvv
```

`forge build` also runs Foundry's own static checks. `src/secure/` and
`src/mocks/` build clean, aside from three spots where the linter's generic
heuristic genuinely does not apply - each has a `forge-lint: disable-next-line`
comment explaining why, right above the line (a `uint32` timestamp truncation
mirroring real Uniswap V2 pairs, and two reentrancy-shaped findings on code
that is already past the point an attacker's reentrancy would matter).
`src/vulnerable/` builds with several real findings - on purpose, since
those (unchecked ETH transfer before a balance update, unchecked ERC20
return values, a missing zero-address check) *are* largely the same bug
classes under test, surfaced by a generic linter instead of a hand-written
exploit. CI enforces this split: any other finding on `src/secure/` or
`src/mocks/` fails the build.

## What's deliberately not here

No deployment scripts, no mainnet fork tests against a real protocol, no
monitoring/detection tooling. This repo's scope is narrow on purpose: prove
each bug class with a real exploit, prove each fix holds against the
identical attack, and keep the whole thing small enough that every line is
readable in one sitting.

## A note on how this was built

I directed this project: I asked for a DeFi defense repo and published it.
Claude (Anthropic's AI) chose the three bug classes, wrote the contracts, the
tests, the CI and this README, and ran the tests. To check the results, clone
the repo and run `forge test` yourself.

## Known issue

`SecureLendingPool.recordObservation()` does not enforce `MIN_PERIOD`, although
a comment in the contract says it does. Observations recorded too close
together leave borrowing disabled until a properly spaced one arrives. Claude
found this on review; it is not fixed yet.

## License

MIT, see [LICENSE](LICENSE).

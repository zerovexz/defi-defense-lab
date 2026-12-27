# defi-defense-lab

[![ci](https://github.com/zerovexz/defi-defense-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/zerovexz/defi-defense-lab/actions/workflows/ci.yml)

Three ways DeFi contracts get robbed. Each one has a broken contract, a test that robs
it, and a fixed contract where the same attack fails. There's also a detector that looks
for price attacks on the real chain.

I'm using this to learn. **Claude wrote the code, tests and docs.** I set the goal, chose
what to build and published it.

## The three bugs

| Bug | Broken | Fixed | Test |
|---|---|---|---|
| Reentrancy | [VulnerableVault](src/vulnerable/VulnerableVault.sol) | [SecureVault](src/secure/SecureVault.sol) | [ReentrancyExploit](test/ReentrancyExploit.t.sol) |
| Price manipulation | [VulnerableLendingPool](src/vulnerable/VulnerableLendingPool.sol) | [SecureLendingPool](src/secure/SecureLendingPool.sol) | [OracleManipulation](test/OracleManipulation.t.sol) |
| Anyone can become owner | [VulnerableTreasury](src/vulnerable/VulnerableTreasury.sol) | [SecureTreasury](src/secure/SecureTreasury.sol) | [AccessControlExploit](test/AccessControlExploit.t.sol) |

**Reentrancy.** The vault sends you your ETH before it writes down that you took it. The
attacker puts in 1 ETH, asks for it back, and asks again each time a payment lands. They
leave with 4 ETH: theirs and three other people's. The fix writes it down first and
blocks calling back in.

**Price manipulation.** The lending pool trusts the price right now. The attacker takes
a flash loan, pushes the price up about 9x, borrows against it and pays the loan back,
all in one transaction. The fix uses an average of two prices at least 30 minutes apart
and refuses if the current price is more than 10% away from it.

**Anyone can become owner.** The treasury's `initialize()` can be called by anyone, more
than once. Whoever gets there first owns it and can empty it. The fix sets the owner when
the contract is created.

## Detection and triage

- [`detector/`](detector/README.md) looks for sharp price moves in Uniswap V2 style
  pools. Tested on six past attacks it wasn't built around, it caught three. The
  other three barely moved the price.
- [`docs/alert_triage.md`](docs/alert_triage.md): every alert it raised on real data,
  checked one by one
- [`docs/case_inverse.md`](docs/case_inverse.md): one real attack, from the alert to what
  happened, with a script that redoes the numbers
- [`docs/validation.md`](docs/validation.md): 24 warnings from Slither sorted into real
  and not, plus three bugs in the "fixed" contracts that Slither missed
- [`docs/triage.md`](docs/triage.md): the same for Foundry's own warnings
- [`docs/incidents.md`](docs/incidents.md): three past hacks and how each could have been
  caught

## Run it

You need [Foundry](https://getfoundry.sh/). On Windows, use WSL.

```bash
git clone --recurse-submodules https://github.com/zerovexz/defi-defense-lab.git
cd defi-defense-lab
forge test -vvv
```

All 24 tests should pass. The contracts in `src/vulnerable/` give warnings when they
build. That's on purpose, they're the broken ones.

## What's still wrong

The average price in `SecureLendingPool` lags the market. Just after a crash,
one transaction can push the spot price back to the average and borrow at the
old price, until the window catches up. Limiting the window to 2 hours shortens
this but does not remove it. See [`docs/validation.md`](docs/validation.md).

## License

MIT, see [LICENSE](LICENSE).

# Three past incidents, from a defender's side

Written by Claude (AI) from the public sources linked under each incident.
These are summaries of secondary reporting and project statements, not
original research. The only on-chain check is the detector replay on Warp
Finance; none of the exploits was reproduced.

## Harvest Finance, October 2020: price manipulation

**What happened.** Large flash-loan-funded trades in Curve's Y pool shifted the
share price of Harvest's USDC and USDT vaults by about 1%, and the attacker
deposited and withdrew around that shift. Reported losses differ: Harvest's own
page says $24M, The Block first reported $33.8M drained with $2.5M returned.

**Detection.** The same address trading a pool heavily in both directions
around a vault deposit and withdrawal. A small percentage move with very large
size matters here, so a price threshold alone would miss it.

**Prevention.** Don't value shares from a pool's momentary state, and don't let
deposit and withdrawal happen in one transaction.

**Would `detector/` catch it?** No. It reads Uniswap V2 style pools, not Curve,
and the move was far below a useful threshold.

Sources: [Harvest post-mortem](https://medium.com/harvest-finance/harvest-flashloan-economic-attack-post-mortem-3cf900d65217),
[Harvest incident page](https://docs.harvest.finance/general-info/security/incidents/fusdc-fusdt-economic-attack-oct-26-2020),
[The Block](https://www.theblock.co/post/82292/defi-protocol-harvest-finance-exploited).

## Warp Finance, December 2020: collateral oracle

**What happened.** Warp accepted Uniswap LP tokens as collateral and priced
them from the pool's live reserves. Flash-loaned trades distorted that
valuation and let the attacker borrow about $7.7M in stablecoins. The team
later reported recovering about $5.85M.

**Detection.** A very large swap in the WETH/DAI pair in the same transaction
as a large borrow against its LP token.

**Prevention.** Value LP tokens from an independent price feed rather than raw
reserves. Warp relaunched with Chainlink oracles.

**Would `detector/` catch it?** Yes, after the fact. Replayed on the DAI/WETH
pair's real logs it raises one alert, on the attack transaction. See
[the replay](../detector/README.md#replayed-against-a-real-attack).

Sources: [SlowMist analysis](https://slowmist.medium.com/analysis-of-warp-finance-hacked-incident-cb12a1af74cc),
[rekt](https://rekt.news/warp-finance-rekt),
[The Block](https://www.theblock.co/news/defi/2020-12-21-defi-protocol-warp-finance-recovered-funds-flash-loan-attack-88645).

## Punk Protocol, August 2021: unprotected initializer

**What happened.** An `initialize()` function could be called again by anyone,
which let the attacker replace the address allowed to withdraw. About $9M was
drained and roughly $5M later returned.

**Detection.** Alert on any `initialize` call, or change to a privileged
address, after deployment.

**Prevention.** Restrict `initialize()` to the deployer and allow it once.
Punk's fix added both.

**Would `detector/` catch it?** No. It only watches prices.

Sources: [Punk compensation plan](https://medium.com/punkprotocol/punk-compensation-plan-and-the-path-forward-c86b6143c01e),
[Halborn](https://halborn.com/explained-the-punk-protocol-hack-august-2021/),
[rekt](https://alpha.rekt.news/punkprotocol-rekt).

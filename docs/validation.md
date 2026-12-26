# Slither triage and validation

Done by Claude (AI), requested by zerovexz. No person has independently
reviewed these verdicts. Tool: Slither 0.11.5 with solc 0.8.26, run on each file
in `src/`, duplicates removed. "Test" means a test in this repo demonstrates the
verdict. "Reading" means it rests on reading the code only.

## Summary

- Slither: 24 distinct findings (6 High, 14 Low, 4 Informational).
- 7 are real, 13 are false positives or not exploitable here, 4 are intentional
  or style.
- Of the 6 High, 5 are real and 1 is a false positive.
- Review found 5 problems Slither did not report, including a way to borrow at
  an old price from the contract that was meant to be the fixed one.

## Verdicts

| Slither check | Where | Count | Verdict | Severity if deployed | Why | Evidence |
|---|---|---|---|---|---|---|
| reentrancy-eth | `VulnerableVault.withdraw` | 1 | Real | Critical | ETH is sent before the balance is cleared. | `test_Vulnerable_DrainedByReentrancy` |
| unchecked-transfer | Pool `depositCollateral` | 1 | Real | High | A token returning `false` still gets credited. | `test_UncheckedTransfer_CreditsCollateralThatNeverArrived` |
| unchecked-transfer | Pool `repay` | 1 | Real | High | Debt is reduced even if payment fails. | Reading |
| unchecked-transfer | Pool `borrow` | 1 | Real | Medium | Debt is recorded even if nothing is sent. | Reading |
| unchecked-transfer | Treasury `sweep` | 1 | Real | Low | `Swept` is emitted even if nothing moved. | Reading |
| missing-zero-check | Treasury `initialize` | 1 | Real, minor | Low | Anyone can set it again, which is the real bug. | `test_MissingZeroCheck_CanBeUndoneByAnyone` |
| reentrancy-events | `VulnerableVault.withdraw` | 1 | Real | Info | Goes away with the reentrancy fix. | Reading |
| arbitrary-send-erc20 | `SafeTransfer.safeTransferFrom` | 1 | False positive | None | The library takes `from`, but every caller passes `msg.sender`. | `test_ArbitraryFrom_ApprovalCannotBeSpentByOthers` (lending pool deposit); other callers by reading |
| reentrancy-events | Pools, treasury, `MockPair` | 8 | Not exploitable here | Info | The tokens have no hooks and the pair is fixed. | Reading |
| reentrancy-benign | Pool deposit, `recordObservation` | 2 | Not exploitable here | Info | Re-entering gains nothing; the pair is fixed. | Reading |
| timestamp | `MockPair`, `SecureLendingPool` | 2 | Accepted | Info | A TWAP needs time, and seconds of drift are small against 30 minutes. | Reading |
| low-level-calls | Both vaults | 2 | Intentional | None | Sending ETH this way is deliberate. | Reading |
| naming-convention | Both treasuries | 2 | Style | None | Underscore-prefixed parameter. | Reading |

## Found by review, not by Slither

| # | Issue | Severity | Status | Evidence |
|---|---|---|---|---|
| R1 | `VulnerableTreasury.initialize` has no access control | Critical (intentional) | Fixed in `SecureTreasury` | `test_Vulnerable_AttackerFrontRunsInitializer` |
| R2 | `VulnerableLendingPool` trusts the spot price | Critical (intentional) | Fixed in `SecureLendingPool` | `test_Vulnerable_SpotPriceManipulationOverBorrows` |
| R3 | `SecureLendingPool` accepted an average of any age | **High (not intentional)** | Partly fixed, see below | `test_StaleTwap_CannotBorrowAtAnOldPrice`, `test_OpenLimit_FreshAverageStillLagsACrash` |
| R4 | Anyone could block borrowing by recording an observation too soon | Medium (not intentional) | Fixed | `test_Griefing_ExtraObservationCannotBlockBorrowing` |
| R5 | A fee-on-transfer token was credited in full | Medium (not intentional) | Fixed | `test_FeeOnTransfer_IsNotCreditedInFull` |

For R3, R4 and R5 the test was written first and failed on the old contract.

### R3: borrowing at an old price

The deviation guard compares the current spot price with the average. Nothing
said how old the average could be. In the test, the price falls about 90% and a
day passes with no observation. One flash-loan transaction then pushes spot back
near the old average, the guard passes, and 1,000,000 USDX is lent against
collateral that was worth about 213,000 before that transaction.

The fix requires the window to be at most 2 hours long and at most 2 hours old.

**It does not remove the problem.** A fresh average lags a crash too, so the
same transaction works until the window catches up
(`test_OpenLimit_FreshAverageStillLagsACrash`). A real protocol would need a
second, independent price source, a much larger safety margin, or both. The fix
also means somebody has to keep recording observations or borrowing stops.

## Earlier triage

[`triage.md`](triage.md) covers the `forge` linter's warnings. It did not find
R3, R4 or R5 either.

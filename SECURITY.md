# Security policy

This repository is a research and teaching lab, not a deployed protocol.
The `src/vulnerable/` contracts are deliberately broken and are never meant
to be deployed anywhere real - they exist so the matching exploit test can
prove the bug, and so the matching `src/secure/` contract can prove the fix.
There is no live deployment, no bug bounty, and nothing here to "disclose"
in the usual sense.

If you find something wrong in a different sense - a secure/ contract that
isn't actually safe against the attack its paired test claims to stop, a
test that passes for the wrong reason, or a vulnerable/ contract whose bug
doesn't match what the README says it demonstrates - that's a real issue
with the repo's accuracy and I'd like to know about it.

## Reporting

Open a GitHub issue, or email the address on my GitHub profile if you'd
rather not do it publicly. Please include:

- Which contract/test pair is affected.
- What you expected it to prove, and what it actually proves (or fails to).
- A minimal `forge test` repro if you have one.

I'll fix the contract, the test, or the README - whichever was wrong - and
credit the report in the changelog unless you'd rather stay anonymous.

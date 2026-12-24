# Identity migration pilot

**Result: passed.** The pilot recreated one cloud account in the target directory and checked its planned attributes and direct memberships. It did not test sign-in or migrate credentials, licences or Microsoft 365 content.

## Why LAB-001 was selected

This fictional account belongs to both a departmental group and an acquisition project group. It also joined an existing dynamic MAM group in the source. Using the two planned memberships rather than copying all source memberships tests that the migration respects the agreed scope.

## Observed results

| Check | Expected | Observed |
| --- | --- | --- |
| Pilot passed | True | True |
| Target account enabled | False | False |
| Attribute mismatches | 0 | 0 |
| Direct memberships verified | 2 | 2 |
| Other direct memberships | 0 | 0 |

The pilot verified membership of `LAB-SG-Acquisition` and `LAB-SG-Finance` by target object ID. No other direct memberships were reported at verification time. The account was deliberately disabled pending a separate activation decision.

## Decision

Proceed to a read-only preview of the remaining nine users, one security group and nine direct memberships. Reuse the pilot objects only if their recorded identities and current state agree. Stop on any unexpected match or membership. Keep the execution journals outside version control.

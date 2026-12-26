# Migration execution record

This sanitised record summarises the observed PowerShell results. It is not a raw event log. Object IDs, tenant domains, full UPNs, credentials and local paths are excluded.

| Checkpoint | Observed result | Decision |
| --- | --- | --- |
| Source discovery | 10 users, 3 groups, 11 direct memberships, 0 exceptions | Use the export as the comparison baseline. |
| Target assessment | 10 users and 3 groups checked; 0 objects flagged | Prepare proposed target identities. |
| Local plan | 10 users, 3 groups, 11 memberships mapped | Pilot LAB-001 only. |
| Pilot | Passed; account disabled; 0 attribute mismatches; 2 memberships verified; 0 other direct memberships | Retain the pilot user and both groups for the batch. |
| Batch preview | 9 users, 1 group and 9 memberships pending; 2 existing memberships verified | Apply the remaining changes. |
| Batch execution | 9 users, 1 group and 9 memberships added | Read back the target. |
| Read-only rerun | 0 users, 0 groups and 0 memberships pending; 11 memberships verified | No further provisioning indicated. This was not a second write run. |
| Separate validation | Passed; 10 users verified, 10 disabled, 3 groups verified, 11 memberships verified; 0 missing, 0 unexpected, 0 exceptions | Close the identity provisioning stage. Keep sign-in blocked. |

## What the comparison established

The expected direct membership counts were 5 for Acquisition, 3 for Finance and 3 for IT. These total 11 relationships, not 11 distinct users. The validation used the creation journals to match object IDs and queried the target for actual members. It compared each user-to-group pair with the source snapshot, so substituting a different member would not pass merely because the count stayed the same.

The user comparison covered the mapped UPN, employee ID, display name, given name, surname, department, job title, usage location, member type and blocked sign-in. The group checks covered names, aliases and security group settings.

## Follow-up tests

These checks used separate test inputs. They do not change the original [validation result](post-migration-validation.md).

| Test | What changed | Observed result |
| --- | --- | --- |
| [Membership mismatch](../scripts/Test-MembershipMismatch.ps1) | In a private copy of the expected Finance list, `LAB-010` replaced `LAB-002`. Both lists still had three members. | Passed. The validator reported only `LAB-010` missing and `LAB-002` unexpected relative to the altered list. |
| [Rollback scope](../scripts/Test-RollbackScope.ps1) | No directory changes. The test compared the creation and membership journals with the plan and fixtures. | Passed. The batch accounted for 9 users, 1 group and 9 memberships. The pilot accounted for 1 user, 2 groups and 2 memberships. |

## What remains untested

The comparison covers a saved source snapshot and three target groups. It does not establish that the source remained unchanged after export, that users could sign in or that they had no other access. The membership mismatch test did not simulate a target UPN or employee ID collision. Recovery from a partial write and live rollback were not tested. See the [rollback plan](rollback-plan.md) for the checks required before any reversal.

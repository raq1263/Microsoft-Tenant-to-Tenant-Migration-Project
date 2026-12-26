# Rollback plan

**Status: offline scope check passed. No live rollback was performed.**

The [offline scope check](../scripts/Test-RollbackScope.ps1) reconciled the private journals with the migration plan and membership fixture. The batch accounted for 9 users, 1 group and 9 memberships. The pilot accounted for 1 user, 2 groups and 2 memberships.

The pilot created Finance and Acquisition. A batch-only reversal would remove the memberships added to those groups during the batch, but retain both groups and the pilot memberships. The check did not inspect the live tenant for new dependencies.

## Trigger and containment

Stop on a wrong tenant, unrecognised object, partial write, unintended access or unexplained comparison failure. Preserve the private source snapshot, plan, pilot journal, batch journal and validation output. Keep target sign-in disabled. If a readback appears incomplete, repeat the read-only check after directory replication before deciding to reverse changes.

## Define the boundary

| Scope | Intended state after reversal |
| --- | --- |
| Batch only | Retain the original disabled pilot account, Finance and Acquisition groups, and the two pilot memberships. Reverse only confirmed batch changes. |
| Pilot and batch | No migration-created target accounts, groups or membership links remain active. Existing target objects and source identities remain untouched. |

The completed batch recorded nine new users, one group and nine memberships. In a failed run, use actual confirmed writes, not those expected totals. Never infer ownership from a display name or prefix.

## Controlled reversal procedure

1. Obtain approval for the intended scope. Verify the target tenant ID against every selected journal entry. Check that the signed-in directory matches. Stop if evidence is missing or contradictory.
2. Match each creation entry to its target object ID and inspect current use. Check for new owners, memberships, role or app assignments, licences, data and other dependencies. If anything was repurposed or cannot be verified, isolate it for manual review rather than deleting it.
3. Work backwards through the selected journals, batch before pilot. For `AddedMember`, the existing script stores the target user ID in `SourceId` and target group ID in `TargetId`. Reverse only that membership link, never the member object as part of this step. Do not remove memberships that pre-date the selected run.
4. Recheck that migration-created groups in scope have no unrelated members or dependencies. Only then consider removing those groups by recorded target ID. For batch-only reversal the only candidate group is IT.
5. Recheck the selected target accounts remain disabled and have no dependencies. Remove only approved, migration-created accounts by recorded target ID. Do not permanently purge deleted objects. Record the UTC time, action, result and any exception in a separate private log.
6. Compare the live state with the selected boundary above. For batch-only reversal, verify the retained pilot by ID and confirm the batch objects are absent. For full reversal, confirm all selected IDs are absent from the active directory and verify pre-existing objects against available evidence. The full migration validator should not be expected to pass after intentional reversal.

## Source MAM decision

The legacy mobile application management (MAM) group remains outside the migration. Dynamic membership processing was intentionally left paused. Neither rollback scope changes that decision. Before any future resumption, review licensing, the rule, existing members and dependent policies. Matching lab accounts may be added when evaluation resumes.

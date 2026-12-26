# Identity migration runbook

**Purpose:** reproduce the lab in two authorised, separate workforce tenants. This is a reference procedure, not an instruction to repeat an already completed migration. Keep the existing plan and journals for verification.

## Before execution

1. Confirm distinct tenant IDs and initial domains. Use separate administrator sessions and record the IDs privately. Check trial expiry and recurring billing.
2. Use PowerShell 7.2 or later with Microsoft.Graph.Authentication, Microsoft.Graph.Users and Microsoft.Graph.Groups. Start in the repository root. Read-only validation uses delegated `User.Read`, `User.Read.All` and `Group.Read.All`. The lab provisioning scripts request `User.ReadWrite.All` and `Group.ReadWrite.All` for writes. Confirm the directory before consenting.
3. Keep the two fictional fixture CSVs under `fixtures/`. Store raw snapshots, assessments, plans, credentials, exception details and execution journals outside the repository. Never publish an import CSV containing passwords.
4. Review dynamic groups, app assignments and Conditional Access scope before creating source accounts. Record any temporary change and its owner. Pausing an existing rule does not remove existing members.

## Lab setup and scope

This workflow is specific to the [ten fictional users](../fixtures/source-users.csv) and [eleven planned memberships](../fixtures/source-memberships.csv). It is not a tenant-wide discovery or a general-purpose migration tool. The scripts use the fixture aliases and group names to define the source scope. They do not discover every domain, application, policy or access dependency.

**Source setup writes immediately.** [Initialise-Source.ps1](../scripts/Initialise-Source.ps1) does not have a preview switch. In a new lab, confirm the source directory, domain, fixture contents and the existing LAB-001 account before running it. It creates missing source accounts enabled. The target pilot and batch are separate: they default to preview and create disabled accounts only after explicit confirmation.

## Execution gates

| Phase | Procedure | Stop if |
| --- | --- | --- |
| Lab setup | Create LAB-001 in the source to match the first fixture. Use the [source setup script](../scripts/Initialise-Source.ps1) for the other nine users and three assigned security groups. | The source anchor, tenant or existing lab objects do not match. |
| Discovery | Run the [source inventory export](../scripts/Export-SourceInventory.ps1) with the source tenant ID and domain. Preserve its timestamped output folder. | Counts differ from 10 users, 3 groups and 11 memberships, or any exceptions appear. |
| Assessment | Run [Test-TargetConflicts.ps1](../scripts/Test-TargetConflicts.ps1) with that export folder and the target tenant ID, before any pilot writes. Check proposed UPNs, employee IDs, group names and aliases. | Any object needs review. Do not adopt an existing object by name. |
| Mapping | Pass the assessment CSV to [New-MigrationPlan.ps1](../scripts/New-MigrationPlan.ps1). Keep the resulting plan folder and original source snapshot together. | A source ID has no mapping, a target identifier is duplicated, or the plan differs from the baseline. |
| Pilot | Preview [Invoke-MigrationPilot.ps1](../scripts/Invoke-MigrationPilot.ps1), confirm the domain and only then use its apply mode. Record the created object IDs. | The disabled user, attributes or two expected direct memberships fail verification. |
| Batch | Preview [Invoke-MigrationBatch.ps1](../scripts/Invoke-MigrationBatch.ps1) using the same plan. For the first batch preview after the pilot, expect 9 users, 1 group and 9 memberships pending and 2 verified. Confirm the target again before applying once. | The preview differs, a journal is missing or any live object conflicts with its recorded ID. |
| Readback | Run the batch script without its apply switch. | Any work remains or fewer than 11 expected relationships are observed. |
| Validation | Compare the original inventory with live target objects using [Test-MigrationResults.ps1](../scripts/Test-MigrationResults.ps1). | The pass flag is false, any exceptions exist or the disabled account count differs from 10. |

## If provisioning stops unexpectedly

1. Preserve the plan, any available journals and the first error. Do not delete a journal, edit a pass flag or repeat a write to clear a failed check.
2. Compare the last recorded operation with the live target. A directory change can succeed before its journal entry is saved. Check object IDs, names and direct membership pairs. Stop if ownership is uncertain.
3. For an existing pilot, `-Verify` checks live state but does not append a new `Checked` event. A successful readback alone does not clear a missing or failed checkpoint. The batch requires a final `Checked` event with `Passed=True`. Treat a discrepancy as a recovery case, not approval to proceed.
4. If the batch stopped part-way through, use its read-only preview to reconcile the current state. Never treat a matching name alone as evidence that an object belongs to this run. Consult the [rollback plan](rollback-plan.md) before considering any reversal.

## Resume verification in a fresh terminal

Open PowerShell in the repository root. You do not need to rerun provisioning or rely on variables from the original session. Use the private `plan-...` folder that contains the three plan CSVs, `pilot-journal.csv` and `batch-journal.csv`. Its parent must contain the original `users.csv`, `groups.csv` and `memberships.csv`. Do not select the altered negative-test copy.

```powershell
$planPath = Read-Host 'Full private plan folder path (without quotes)'
$targetId = [guid](Read-Host 'Target tenant ID')
.\scripts\Test-MigrationResults.ps1 -PlanPath $planPath -TargetTenantId $targetId
```

Sign in to the target when prompted. Expect 10 users, 10 disabled accounts, 3 groups, 11 direct memberships and no exceptions. Keep the detailed exceptions CSV private, even if it is empty. Review the generated Markdown summary and copy only that summary into `docs/`.

## Repeat the two follow-up checks

Use the same terminal after the baseline passes. These checks serve different purposes:

1. **Membership mismatch:** [Test-MembershipMismatch.ps1](../scripts/Test-MembershipMismatch.ps1) changes a private copy of the expected list and reads the live target. The test passes only if the validator identifies the two intended differences and no others. Never change the target to match that copy.
2. **Rollback scope:** [Test-RollbackScope.ps1](../scripts/Test-RollbackScope.ps1) reads local files only. It checks which changes belong to each phase, not whether the live tenant is safe to roll back.

```powershell
.\scripts\Test-MembershipMismatch.ps1 -PlanPath $planPath -TargetTenantId $targetId
.\scripts\Test-RollbackScope.ps1 -PlanPath $planPath
```

Compare the output with the [execution record](execution-record.md#follow-up-tests). If a check fails, preserve the original evidence and investigate before making any change. Do not rerun `-Apply` to resolve a validation failure. See the [rollback plan](rollback-plan.md).

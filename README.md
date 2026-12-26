# Microsoft Entra tenant-to-tenant identity migration lab

I simulated an acquisition using two independent Microsoft Entra workforce tenants. The acquiring company needed to recreate employee accounts and assigned security groups without carrying over unrelated access from the source directory.

**Result:** I verified 10 accounts, 3 assigned security groups and all 11 direct memberships against the source snapshot. No memberships were missing or unexpected in the three groups. All 10 accounts remained disabled, so this result covers provisioning rather than sign-in.

[Architecture and design decisions](docs/migration-overview.md) | [Execution record](docs/execution-record.md) | [Validation report](docs/post-migration-validation.md)

## What the validation proved

A group can have the right number of members and still contain the wrong people. I compared individual user-to-group pairs from the source export with live target memberships. The creation journals linked the old and new object IDs; the target directory supplied the evidence of membership.

| Check | Expected | Observed |
| --- | ---: | ---: |
| Users passing identity checks | 10 | 10 |
| Target accounts with sign-in blocked | 10 | 10 |
| Assigned security groups | 3 | 3 |
| Direct memberships | 11 | 11 |
| Missing memberships | 0 | 0 |
| Unexpected memberships in the three groups | 0 | 0 |
| Validation exceptions | 0 | 0 |

Two accounts tested different failure modes:

- **LAB-001: overlapping access.** The pilot account belonged to Finance and Acquisition. A legacy dynamic group also picked it up in the source tenant. I excluded that group from the migration and verified that the target account had exactly the two intended direct memberships.
- **LAB-010: no in-scope group memberships.** I inventoried users independently of groups. That kept this account in scope even though it appeared in none of the three membership lists.

### Negative test: correct count, wrong member

I replaced `LAB-002` with `LAB-010` in a private copy of the expected Finance membership list. The altered list and the live group each had three members. A count alone would have passed.

The [membership mismatch test](scripts/Test-MembershipMismatch.ps1) detected exactly two differences against the altered copy: `LAB-010` was missing from the target and `LAB-002` was unexpected. Neither tenant nor the original export changed. The original validation result remained at **zero exceptions**.

## How the migration worked

I used two separate Microsoft Entra workforce tenants: an Entra ID Free source and a Microsoft 365 Business Basic trial target. The workflow used PowerShell 7 and the Microsoft Graph PowerShell SDK. Each target account received a new object ID and kept its sign-in alias under the target tenant's initial domain.

| Stage | What I did | Evidence |
| --- | --- | --- |
| Discovery | Compared the source export with the fictional baseline across Finance, IT and Operations. | [Users](fixtures/source-users.csv) and [memberships](fixtures/source-memberships.csv) |
| Assessment | Checked proposed user principal names (UPNs), employee IDs, group names and aliases against the target. No objects required review. | [Pre-migration assessment](docs/pre-migration-assessment.md) |
| Preparation | Mapped source IDs to proposed target identities and checked that every planned membership referred to a known user and group. | [Mapping script](scripts/New-MigrationPlan.ps1) |
| Pilot | Created one disabled user and two groups, then verified both memberships before proceeding. | [Pilot results](docs/pilot-results.md) |
| Batch | Reused the pilot objects and added nine users, the IT group and nine memberships. A read-only rerun found no further changes to make. | [Batch script](scripts/Invoke-MigrationBatch.ps1) |
| Validation | Checked account attributes, mapped UPNs, disabled status, group settings and direct membership pairs against the saved source inventory. | [Validation script](scripts/Test-MigrationResults.ps1) |

## Reproducing the lab

The scripts are deliberately scoped to the supplied fictional dataset. [Source setup](scripts/Initialise-Source.ps1) writes to the source directory; [discovery](scripts/Export-SourceInventory.ps1) reads the selected objects only. Neither step is a tenant-wide assessment.

Start with the [migration runbook](docs/migration-runbook.md) and [risk register](docs/risk-register.md). Use two authorised lab tenants with separate administrator accounts. Check the target domain and preview the proposed changes before using `-Apply` in the [pilot](scripts/Invoke-MigrationPilot.ps1) or batch script.

The [fixtures](fixtures/) contain fictional data. Keep actual tenant exports, mapping files, credentials, execution journals and detailed exceptions outside the repository. Retain the private journals for validation and recovery.

## Scope and limitations

This project demonstrates **identity recreation and membership validation**, not a full Microsoft 365 cutover. It did not migrate passwords, MFA registrations, Conditional Access or Intune policies, mailboxes, OneDrive files, SharePoint sites or Teams content. It did not configure native cross-tenant synchronisation or test end-user sign-in.

The comparison used a saved source snapshot, not a continuous check for later changes. The [rollback plan](docs/rollback-plan.md) describes how to reverse the batch separately from the pilot. The [offline scope check](scripts/Test-RollbackScope.ps1) distinguished the batch changes from the pilot. I did not perform a live rollback.

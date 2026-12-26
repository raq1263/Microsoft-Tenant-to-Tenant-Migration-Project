# Microsoft Entra tenant-to-tenant identity migration lab

An acquiring company needs to recreate employee identities in its own Microsoft 365 directory without copying unrelated access from the acquired business. I used Microsoft Graph PowerShell to recreate a defined set of cloud identities in a separate workforce tenant, then compared the target with the saved source inventory.

**Result:** 10 users, 3 assigned security groups and 11 direct memberships verified. No missing or unexpected membership pairs and no validation exceptions. All 10 target accounts remained disabled by design.

## Architecture

```mermaid
flowchart TD
  F["GitHub: fictional users and membership fixtures"] -->|Expected scope| E["Read-only discovery"]
  S["Source workforce tenant: Entra ID Free"] -->|Microsoft Graph| E
  E --> I["Private source inventory"]
  I --> A["Target conflict assessment and mapping"]
  T["Target workforce tenant: Business Basic trial"] -->|Read existing identities| A
  A --> P["Pilot: 1 user, 2 groups, 2 memberships"]
  P -->|Pilot passed| B["Batch: 9 users, 1 group, 9 memberships"]
  P -->|Create| T
  B -->|Create| T
  P --> J["Private source-to-target ID journals"]
  B --> J
  I -->|Expected| V["Compare users, groups and membership pairs"]
  J -->|Correlate IDs| V
  T -->|Read live state| V
  V --> R["GitHub: aggregate validation results"]
  V --> X["Private exception details"]
```

The arrows show separate script runs, not a persistent synchronisation connection. The assessment reads the target before provisioning. Validation reads it again after provisioning. The source was populated during lab setup. The migration itself read the source inventory and provisioned new objects in the target.

## Design decisions

- **Recreate rather than synchronise.** Each target account has a new object ID. The UPN retains the source alias and uses the target initial domain. Creation journals link the two object IDs. A matching name alone is not proof of identity.
- **Preserve intended access, not all existing access.** The first lab user joined a legacy dynamic mobile application management (MAM) group. I paused rule processing and excluded that group from the mapping. Only the three explicitly selected security groups were in scope.
- **Test both overlapping and absent memberships.** LAB-001 belongs to Finance and Acquisition. LAB-010 has no planned memberships and still had to appear in the target. Enumerating only group members would have missed that account.
- **Separate provisioning from activation.** All target accounts were created disabled. Validation checked that deliberate difference instead of copying source sign-in status.

## Evidence and limits

See the [execution record](execution-record.md), [runbook](migration-runbook.md), [risk register](risk-register.md) and [rollback plan](rollback-plan.md).

This lab did not test sign-in, password or MFA transfer, native cross-tenant synchronisation, policy migration, domain transfer, mailbox or file migration, Teams content, live cutover or source retirement. No Microsoft 365 groups were included in the verified totals. The [offline scope check](../scripts/Test-RollbackScope.ps1) passed. No live rollback was performed.

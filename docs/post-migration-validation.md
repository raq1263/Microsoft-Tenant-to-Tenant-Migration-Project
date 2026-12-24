# Post-migration identity validation

Checked at 2026-12-24 02:08:42 UTC. Overall pass: **True**.

| Check | Expected | Observed |
| --- | ---: | ---: |
| Users passing all identity checks | 10 | 10 |
| Target accounts deliberately disabled | 10 | 10 |
| Assigned security groups passing configuration checks | 3 | 3 |
| Expected direct membership pairs present | 11 | 11 |
| Missing membership pairs | 0 | 0 |
| Unexpected membership pairs in the three groups | 0 | 0 |
| Exceptions | 0 | 0 |

## Method and scope

The check compared the saved source inventory with live target objects. Creation journals supplied the source and target ID mappings. The validation read group members directly from the target rather than trusting membership write logs. Users were checked independently of group membership, including the account with no planned memberships.

The expected UPN retains the source alias and uses the target initial domain. Checks cover employee ID, display name, given name, surname, department, job title, usage location, member type and blocked sign-in. Account enablement was intentionally not copied. The group checks cover names, aliases and assigned security group settings.

This is a scoped identity recreation lab. It does not test authentication, access outside the three groups, changes in the source after export, policy migration or Microsoft 365 content migration.

#requires -Version 7.2
# Compare the original scoped inventory with current target objects. No directory writes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$PlanPath, [Parameter(Mandatory)][guid]$TargetTenantId)
$ErrorActionPreference = 'Stop'
$PlanPath = (Resolve-Path -LiteralPath $PlanPath).ProviderPath
$source = Split-Path -Parent $PlanPath
$users = @(Import-Csv -LiteralPath (Join-Path $source 'users.csv'))
$groups = @(Import-Csv -LiteralPath (Join-Path $source 'groups.csv'))
$pairs = @(Import-Csv -LiteralPath (Join-Path $source 'memberships.csv'))
$journal = @('pilot-journal.csv','batch-journal.csv' | ForEach-Object { Import-Csv -LiteralPath (Join-Path $PlanPath $_) })
if ($users.Count -ne 10 -or $groups.Count -ne 3 -or $pairs.Count -ne 11) { throw 'Unexpected source baseline. Check the original export folder.' }
if (!$journal.Count -or @($journal | Where-Object { $_.TenantId -ne $TargetTenantId.ToString() }).Count) { throw 'Check the target tenant ID and both journals.' }
# Use creation IDs for correlation, never the recorded membership actions as evidence.
$map = @{}; $reverse = @{}
foreach ($r in $journal) {
    if ($r.Action -notin 'CreatedUser','CreatedGroup') { continue }
    $map.Add($r.SourceId, $r.TargetId); $reverse.Add($r.TargetId, $r.SourceId)
}
$issues = [Collections.Generic.List[object]]::new()
function Add-Issue($Type,$ObjectRef,$Detail) {
    $issues.Add([pscustomobject]@{Type=$Type; ObjectRef=$ObjectRef; Detail=$Detail})
}
$expected = @{}; $actual = @{}
foreach ($pair in $pairs) {
    if ($pair.GroupId -notin $groups.Id -or $pair.MemberId -notin $users.Id) { throw 'Source membership has an unknown endpoint.' }
    $expected.Add("$($pair.GroupId)/$($pair.MemberId)",$true)
}
$fields = 'EmployeeId','DisplayName','GivenName','Surname','Department','JobTitle','UsageLocation'
$usersOK = 0; $groupsOK = 0; $disabled = 0
Connect-MgGraph -TenantId $TargetTenantId -Scopes 'User.Read','User.Read.All','Group.Read.All' -ContextScope Process -NoWelcome
try {
    $org = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id,verifiedDomains').value[0]
    $initial = @($org.verifiedDomains | Where-Object isInitial)
    if ($org.id -ne $TargetTenantId.ToString() -or $initial.Count -ne 1) { throw 'Cannot confirm target directory.' }
    $domain = $initial[0].name
    if (!$domain -or ($users.UserPrincipalName -like "*@$domain")) { throw 'Check the source and target domains.' }
    $props = $fields + @('Id','UserPrincipalName','AccountEnabled','UserType')
    $liveUsers = @(Get-MgUser -All -Property $props)
    $liveGroups = @(Get-MgGroup -All -Property Id,DisplayName,MailNickname,SecurityEnabled,MailEnabled,GroupTypes,IsAssignableToRole)
    foreach ($u in $users) {
        $before = $issues.Count
        $id = $map[$u.Id]; $upn = ($u.UserPrincipalName -split '@')[0] + '@' + $domain
        $hit = @($liveUsers | Where-Object { $_.Id -eq $id })
        if (!$id -or $hit.Count -ne 1) { Add-Issue User $u.EmployeeId 'Missing mapped target account'; continue }
        $t = $hit[0]
        if (@($liveUsers | Where-Object { $_.Id -ne $id -and ($_.EmployeeId -eq $u.EmployeeId -or $_.UserPrincipalName -eq $upn) }).Count) { Add-Issue User $u.EmployeeId 'Duplicate target identifier' }
        foreach ($f in $fields) { if ($u.$f -cne $t.$f) { Add-Issue User $u.EmployeeId "Mismatch: $f" } }
        if ($t.UserPrincipalName -ne $upn -or $t.UserType -ne 'Member') { Add-Issue User $u.EmployeeId 'Incorrect target UPN or user type' }
        if ($t.AccountEnabled -eq $false) { $disabled++ } else { Add-Issue User $u.EmployeeId 'Expected disabled account' }
        if ($before -eq $issues.Count) { $usersOK++ }
    }
    foreach ($g in $groups) {
        $before = $issues.Count; $id = $map[$g.Id]; $name = $g.DisplayName
        $hit = @($liveGroups | Where-Object { $_.Id -eq $id })
        if (!$id -or $hit.Count -ne 1) { Add-Issue Group $name 'Missing mapped target group'; continue }
        $t = $hit[0]
        if (@($liveGroups | Where-Object { $_.Id -ne $id -and ($_.DisplayName -eq $name -or $_.MailNickname -eq $name) }).Count) { Add-Issue Group $name 'Duplicate target name or alias' }
        if ($t.DisplayName -ne $name -or $t.MailNickname -ne $name -or !$t.SecurityEnabled -or $t.MailEnabled -or $t.GroupTypes.Count -or $t.IsAssignableToRole) { Add-Issue Group $name 'Incorrect name, alias or security group settings' }
        if ($before -eq $issues.Count) { $groupsOK++ }
        foreach ($m in (Get-MgGroupMember -GroupId $id -All)) {
            $sourceId = $reverse[$m.Id]
            if (!$sourceId) { $sourceId = "Unmapped:$($m.Id)" }
            $actual.Add("$($g.Id)/$sourceId",$true)
        }
    }
} finally { Disconnect-MgGraph | Out-Null }
$missing = @($expected.Keys | Where-Object { !$actual.ContainsKey($_) })
$extra = @($actual.Keys | Where-Object { !$expected.ContainsKey($_) })
foreach ($key in $missing) { Add-Issue Membership $key 'Missing direct membership' }
foreach ($key in $extra) { Add-Issue Membership $key 'Unexpected direct membership' }
$matched = $expected.Count - $missing.Count
$pass = $issues.Count -eq 0
$now = [datetime]::UtcNow
$out = Join-Path $PlanPath ('validation-' + $now.ToString('yyyyMMdd-HHmmss-fff'))
New-Item -ItemType Directory -Path $out | Out-Null
$csv = Join-Path $out 'exceptions.csv'
if ($issues.Count) { $issues | Export-Csv -LiteralPath $csv -NoTypeInformation } else { 'Type,ObjectRef,Detail' | Set-Content -LiteralPath $csv }
# Only aggregate values and a UTC timestamp are included in the public report.
@"
# Post-migration identity validation

Checked at $($now.ToString('yyyy-MM-dd HH:mm:ss')) UTC. Overall pass: **$pass**.

| Check | Expected | Observed |
| --- | ---: | ---: |
| Users passing all identity checks | 10 | $usersOK |
| Target accounts deliberately disabled | 10 | $disabled |
| Assigned security groups passing configuration checks | 3 | $groupsOK |
| Expected direct membership pairs present | 11 | $matched |
| Missing membership pairs | 0 | $($missing.Count) |
| Unexpected membership pairs in the three groups | 0 | $($extra.Count) |
| Exceptions | 0 | $($issues.Count) |

## Method and scope

The check compared the saved source inventory with live target objects. Creation journals supplied the source and target ID mappings. The validation read group members directly from the target rather than trusting membership write logs. Users were checked independently of group membership, including the account with no planned memberships.

The expected UPN retains the source alias and uses the target initial domain. Checks cover employee ID, display name, given name, surname, department, job title, usage location, member type and blocked sign-in. Account enablement was intentionally not copied. The group checks cover names, aliases and assigned security group settings.

This is a scoped identity recreation lab. It does not test authentication, access outside the three groups, changes in the source after export, policy migration or Microsoft 365 content migration.
"@ | Set-Content -LiteralPath (Join-Path $out 'post-migration-validation.md')
[pscustomobject]@{Passed=$pass; UsersVerified=$usersOK; DisabledAccounts=$disabled; GroupsVerified=$groupsOK; MembershipsVerified=$matched; Missing=$missing.Count; Unexpected=$extra.Count; Exceptions=$issues.Count; Output=$out} | Format-List

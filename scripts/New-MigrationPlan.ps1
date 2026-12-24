#requires -Version 7.2
# Local preparation only. No Graph connection, credentials or tenant changes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Assessment)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$dir = (Get-Item -LiteralPath $Assessment).DirectoryName
$checks = @(Import-Csv -LiteralPath $Assessment)
$users = @(Import-Csv -LiteralPath (Join-Path $dir 'users.csv'))
$groups = @(Import-Csv -LiteralPath (Join-Path $dir 'groups.csv'))
$pairs = @(Import-Csv -LiteralPath (Join-Path $dir 'memberships.csv'))
if ($users.Count -ne 10 -or $groups.Count -ne 3 -or $pairs.Count -ne 11 -or $checks.Count -ne 13) {
    throw 'Inventory or assessment count differs from the lab baseline. Review the input files.'
}
$issues = Join-Path $dir 'exceptions.txt'
if ((Test-Path -LiteralPath $issues) -and (Get-Content -LiteralPath $issues -Raw)) { throw 'Review source exceptions first.' }
$proposals = @{}; $userMap = @{}; $groupMap = @{}; $seen = @{}
foreach ($row in $checks) {
    if ($row.Status -ne 'Clear' -or !$row.SourceId -or !$row.ProposedName -or $row.Type -notin 'User','Group') {
        throw 'Missing or unresolved assessment data. Review the report.'
    }
    $proposals.Add("$($row.Type):$($row.SourceId)", $row.ProposedName)
    $seen.Add("$($row.Type):$($row.ProposedName)", $true)
}
$userPlan = @(foreach ($u in $users) {
    $upn = $proposals["User:$($u.Id)"]
    $alias, $sourceDomain = $u.UserPrincipalName -split '@',2
    if (!$u.Id -or !$u.EmployeeId -or !$sourceDomain -or $upn -notmatch '^[^@\s]+@[a-z0-9-]+\.onmicrosoft\.com$' -or
        ($upn -split '@')[0] -ne $alias -or $upn -eq $u.UserPrincipalName) { throw 'Invalid user mapping or unchanged source UPN.' }
    $seen.Add("Employee:$($u.EmployeeId)", $true)
    $userMap.Add($u.Id, $upn)
    [pscustomobject]@{
        SourceUserId=$u.Id; EmployeeId=$u.EmployeeId; SourceUPN=$u.UserPrincipalName; TargetUPN=$upn
        DisplayName=$u.DisplayName; GivenName=$u.GivenName; Surname=$u.Surname; Department=$u.Department
        JobTitle=$u.JobTitle; UsageLocation=$u.UsageLocation; SourceAccountEnabled=$u.AccountEnabled
    }
})
$domains = @($userPlan.TargetUPN | ForEach-Object { ($_ -split '@')[1] } | Sort-Object -Unique)
if ($domains.Count -ne 1) { throw 'Multiple proposed target domains.' }
$groupPlan = @(foreach ($g in $groups) {
    $name = $proposals["Group:$($g.Id)"]
    if (!$g.Id -or !$name -or $name -ne $g.DisplayName -or $g.SecurityEnabled -ne 'True' -or $g.MailEnabled -ne 'False') { throw 'Unexpected group mapping or type.' }
    $groupMap.Add($g.Id, $name)
    [pscustomobject]@{SourceGroupId=$g.Id; TargetDisplayName=$name; MailNickname=$name; SecurityEnabled=$true; MailEnabled=$false}
})
$memberPlan = @(foreach ($m in $pairs) {
    $name = $groupMap[$m.GroupId]; $upn = $userMap[$m.MemberId]
    if (!$name -or !$upn -or $name -ne $m.Group) { throw 'Unmatched source membership. Review memberships.csv.' }
    $seen.Add("Pair:$($m.GroupId):$($m.MemberId)", $true)
    [pscustomobject]@{SourceGroupId=$m.GroupId; SourceUserId=$m.MemberId; TargetGroup=$name; TargetUPN=$upn}
})
$out = Join-Path $dir ('plan-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
New-Item -ItemType Directory -Path $out | Out-Null
$userPlan | Export-Csv -LiteralPath (Join-Path $out 'user-plan.csv') -NoTypeInformation
$groupPlan | Export-Csv -LiteralPath (Join-Path $out 'group-plan.csv') -NoTypeInformation
$memberPlan | Export-Csv -LiteralPath (Join-Path $out 'membership-plan.csv') -NoTypeInformation
[pscustomobject]@{UsersPlanned=$userPlan.Count; GroupsPlanned=$groupPlan.Count; MembershipsPlanned=$memberPlan.Count; Output=$out} | Format-List

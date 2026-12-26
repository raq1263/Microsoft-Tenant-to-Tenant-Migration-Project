#requires -Version 7.2
# Offline check for this lab only. No Graph connection, file writes or removal commands.
[CmdletBinding()]
param([string]$PlanPath)
$ErrorActionPreference = 'Stop'
if (!$PlanPath) {
    # Only original plan folders, never negative-control copies. Do not guess between runs.
    $plans = @(Get-ChildItem -LiteralPath "$HOME/EntraLab-Private" -Directory -Filter 'source-*' |
        ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'plan-*' } |
        Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'pilot-journal.csv')) -and
                       (Test-Path -LiteralPath (Join-Path $_.FullName 'batch-journal.csv')) })
    if ($plans.Count -ne 1) { throw "Found $($plans.Count) candidate plans. Supply -PlanPath with the original completed plan folder." }
    $PlanPath = $plans[0].FullName
}
function Read-Table([string]$FileName) { Import-Csv -LiteralPath (Join-Path $PlanPath $FileName) }
$users = @(Read-Table 'user-plan.csv')
$groups = @(Read-Table 'group-plan.csv')
$members = @(Read-Table 'membership-plan.csv')
$pilotLog = @(Read-Table 'pilot-journal.csv')
$batchLog = @(Read-Table 'batch-journal.csv')
if ($users.Count -ne 10 -or $groups.Count -ne 3 -or $members.Count -ne 11) { throw 'Unexpected plan totals.' }
if ($pilotLog[-1].Action -ne 'Checked' -or $pilotLog[-1].Key -ne 'Passed=True' -or $batchLog[-1].Action -ne 'Completed') { throw 'Incomplete pilot or batch. Review the original journals.' }
$tenants = @(($pilotLog + $batchLog) | Select-Object -ExpandProperty TenantId -Unique)
if ($tenants.Count -ne 1 -or !($tenants[0] -as [guid])) { throw 'Journals must identify a single target tenant.' }
$pilotKeys = 'LAB-001','LAB-SG-Finance','LAB-SG-Acquisition'
$expected = @{}; $pairs = @{}; $targetKeys = @{}; $seen = @{}; $edges = @{}
foreach ($u in $users) { $expected.Add($u.EmployeeId, "CreatedUser/$($u.SourceUserId)") }
foreach ($g in $groups) { $expected.Add($g.TargetDisplayName, "CreatedGroup/$($g.SourceGroupId)") }
$fixtures = Join-Path (Split-Path $PSScriptRoot) 'fixtures/source-memberships.csv'
foreach ($e in (Import-Csv -LiteralPath $fixtures)) { $pairs.Add("$($e.Group)/$($e.EmployeeId)", $true) }
if ($pairs.Count -ne 11) { throw 'Unexpected fixture size.' }
foreach ($m in $members) {
    $u = @($users | Where-Object SourceUserId -eq $m.SourceUserId)
    if ($u.Count -ne 1 -or $u[0].TargetUPN -ne $m.TargetUPN -or $expected[$m.TargetGroup] -ne "CreatedGroup/$($m.SourceGroupId)") { throw 'Invalid plan relationship.' }
    $edge = "$($m.TargetGroup)/$($u[0].EmployeeId)"
    if (!$pairs.ContainsKey($edge)) { throw 'Membership plan differs from fixtures.' }
    $pairs.Remove($edge)
}
$summary = @(foreach ($stage in 'Pilot','Batch') {
    $rows = if ($stage -eq 'Pilot') { $pilotLog } else { $batchLog }
    $userCount = 0; $groupCount = 0; $memberCount = 0
    foreach ($r in $rows) {
        if ($r.Action -in 'Started','Checked','Completed') { continue }
        if ($r.Action -notin 'CreatedUser','CreatedGroup','AddedMember') { throw 'Unknown change in journal.' }
        $target = ([guid]$r.TargetId).ToString()
        if ($r.Action -eq 'AddedMember') {
            # In membership rows SourceId is the TARGET user ID, TargetId the TARGET group ID.
            $person = $targetKeys[([guid]$r.SourceId).ToString()]; $group = $targetKeys[$target]
            if (!$person -or !$group -or $group -ne $r.Key) { throw 'Unmapped membership endpoint.' }
            $edges.Add("$group/$person",$stage)
            if (($person -eq 'LAB-001') -ne ($stage -eq 'Pilot')) { throw 'Pilot and batch memberships overlap.' }
            $memberCount++; continue
        }
        if ($expected[$r.Key] -ne "$($r.Action)/$($r.SourceId)" -or (($r.Key -in $pilotKeys) -ne ($stage -eq 'Pilot'))) { throw 'Unexpected object or phase in journal.' }
        $targetKeys.Add($target,$r.Key); $seen.Add($r.Key,$stage)
        if ($r.Action -eq 'CreatedUser') { $userCount++ } else { $groupCount++ }
    }
    [pscustomobject]@{Scope=$(if ($stage -eq 'Pilot') {'Retain pilot'} else {'Reverse batch'}); Users=$userCount; Groups=$groupCount; Memberships=$memberCount}
})
if ($seen.Count -ne 13 -or $edges.Count -ne 11 -or $seen['LAB-SG-IT'] -ne 'Batch') { throw 'Incomplete object or membership coverage.' }
foreach ($e in (Import-Csv -LiteralPath $fixtures)) {
    if (!$edges.ContainsKey("$($e.Group)/$($e.EmployeeId)")) { throw 'Journal differs from expected direct memberships.' }
}
$summary | Format-Table -AutoSize
Write-Output 'RollbackScopePassed: True (offline only; no tenant changes)'

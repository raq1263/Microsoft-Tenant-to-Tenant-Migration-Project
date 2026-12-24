#requires -Version 7.2
# Read-only unless -Apply is supplied and confirmed. Run from the same private plan as the pilot.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$PlanPath, [Parameter(Mandatory)][guid]$TargetTenantId, [switch]$Apply)
$ErrorActionPreference = 'Stop'
$PlanPath = (Resolve-Path -LiteralPath $PlanPath).ProviderPath
$fixtures = Join-Path (Split-Path $PSScriptRoot) 'fixtures'
$users = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'user-plan.csv'))
$groups = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'group-plan.csv'))
$pairs = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'membership-plan.csv'))
$baseline = @(Import-Csv -LiteralPath (Join-Path $fixtures 'source-users.csv'))
$edges = @(Import-Csv -LiteralPath (Join-Path $fixtures 'source-memberships.csv'))
$pilotRows = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'pilot-journal.csv'))
$log = Join-Path $PlanPath 'batch-journal.csv'
$history = @($pilotRows)
if (Test-Path -LiteralPath $log) { $history += @(Import-Csv -LiteralPath $log) }
if ($users.Count -ne 10 -or $groups.Count -ne 3 -or $pairs.Count -ne 11 -or $baseline.Count -ne 10 -or $edges.Count -ne 11) { throw 'Unexpected inventory size.' }
if (@($history | Where-Object { $_.TenantId -ne $TargetTenantId.ToString() }).Count) { throw 'Journal and target tenant differ.' }
if ($pilotRows[-1].Action -ne 'Checked' -or $pilotRows[-1].Key -ne 'Passed=True') { throw 'No passing pilot checkpoint in this plan.' }
$ids = @{}; $sources = @{}; $employee = @{}; $groupSource = @{}
$knownPairs = @{}; $fields = 'EmployeeId','GivenName','Surname','Department','JobTitle','UsageLocation'
$names = 'LAB-SG-Acquisition','LAB-SG-Finance','LAB-SG-IT'
foreach ($r in $history) {
    if ($r.Action -in 'CreatedUser','CreatedGroup') {
        $ids.Add($r.Key, ([guid]$r.TargetId).ToString()); $sources.Add($r.Key, $r.SourceId)
    }
    if ($r.Action -eq 'AddedMember') { $knownPairs.Add("$($r.TargetId)/$($r.SourceId)",$true) }
}
if (!$ids['LAB-001'] -or !$ids[$names[0]] -or !$ids[$names[1]]) { throw 'Pilot object IDs are missing.' }
$scopes = if ($Apply) { 'User.Read','User.ReadWrite.All','Group.ReadWrite.All' } else { 'User.Read','User.Read.All','Group.Read.All' }
# Store the same action and ID columns as the pilot. Never write credentials to the journal.
function Write-Journal($Action,$Key,$SourceId,$TargetId) {
    [pscustomobject]@{Utc=[datetime]::UtcNow.ToString('o'); TenantId=$TargetTenantId; Action=$Action; Key=$Key; SourceId=$SourceId; TargetId=$TargetId} |
        Export-Csv -LiteralPath $log -Append -NoTypeInformation
}
Connect-MgGraph -TenantId $TargetTenantId -Scopes $scopes -ContextScope Process -NoWelcome
try {
    $org = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id,verifiedDomains').value[0]
    $domains = @($org.verifiedDomains | Where-Object isInitial)
    if ($org.id -ne $TargetTenantId.ToString() -or $domains.Count -ne 1) { throw 'Incorrect target tenant or initial domain.' }
    $domain = $domains[0].name
    $props = $fields + @('Id','DisplayName','UserPrincipalName','AccountEnabled','UserType')
    $liveUsers = @(Get-MgUser -All -Property $props)
    $liveGroups = @(Get-MgGroup -All -Property Id,DisplayName,MailNickname,SecurityEnabled,MailEnabled,GroupTypes,Description,IsAssignableToRole)
    $newUsers = @(foreach ($u in $users) {
        $k = $u.EmployeeId
        $ref = @($baseline | Where-Object EmployeeId -eq $k)
        if ($ref.Count -ne 1 -or $ref[0].Alias -notmatch '^lab\.[a-z]+\.[a-z]+$' -or $u.TargetUPN -ne "$($ref[0].Alias)@$domain" -or $u.SourceUPN -eq $u.TargetUPN) { throw "Invalid mapping: $k" }
        if ($u.DisplayName -ne "$($u.GivenName) $($u.Surname)") { throw "Check display name: $k" }
        foreach ($f in $fields) { if ($u.$f -ne $ref[0].$f) { throw "Fixture mismatch: $k / $f" } }
        $employee.Add($u.TargetUPN,$k)
        $sourcesMatch = $sources[$k] -eq $u.SourceUserId
        $found = @($liveUsers | Where-Object { $_.UserPrincipalName -eq $u.TargetUPN -or $_.EmployeeId -eq $k })
        if (!$ids[$k]) { if ($found.Count) { throw "Unrecorded user collision: $k" }; $u; continue }
        if (!$sourcesMatch -or $found.Count -ne 1 -or $found[0].Id -ne $ids[$k] -or $found[0].UserPrincipalName -ne $u.TargetUPN -or $found[0].AccountEnabled -ne $false -or $found[0].UserType -ne 'Member') { throw "Recorded user changed: $k" }
        foreach ($f in ($fields + 'DisplayName')) { if ($found[0].$f -ne $u.$f) { throw "Target mismatch: $k / $f" } }
    })
    $newGroups = @(foreach ($g in $groups) {
        $n = $g.TargetDisplayName
        if ($n -notin $names -or $g.MailNickname -ne $n -or $g.SecurityEnabled -ne 'True' -or $g.MailEnabled -ne 'False') { throw 'Unexpected group plan.' }
        $groupSource.Add($n,$g.SourceGroupId)
        $found = @($liveGroups | Where-Object { $_.DisplayName -eq $n -or $_.MailNickname -eq $n })
        if (!$ids[$n]) { if ($found.Count) { throw "Unrecorded group collision: $n" }; $n; continue }
        if ($found.Count -ne 1 -or $found[0].Id -ne $ids[$n] -or $sources[$n] -ne $g.SourceGroupId) { throw "Recorded group mismatch: $n" }
        $live = $found[0]
        if ($live.DisplayName -ne $n -or $live.MailNickname -ne $n -or !$live.SecurityEnabled -or $live.MailEnabled -or $live.GroupTypes.Count -or $live.IsAssignableToRole -or $live.Description -ne 'Acquisition identity lab | target pilot') { throw "Group changed: $n" }
    })
    $expected = @{}; $observed = @{}
    foreach ($m in $pairs) {
        $k = $employee[$m.TargetUPN]; $n = $m.TargetGroup
        $ref = @($users | Where-Object EmployeeId -eq $k)
        if ($ref.Count -ne 1 -or $ref[0].SourceUserId -ne $m.SourceUserId -or $n -notin $names -or $groupSource[$n] -ne $m.SourceGroupId) { throw 'Invalid membership mapping.' }
        $expected.Add("$n/$k",$true)
    }
    foreach ($e in $edges) { if (!$expected["$($e.Group)/$($e.EmployeeId)"]) { throw 'Membership plan differs from fixtures.' } }
    foreach ($n in $names) {
        if (!$ids[$n]) { continue }
        foreach ($member in (Get-MgGroupMember -GroupId $ids[$n] -All)) {
            $key = "$($ids[$n])/$($member.Id)"
            if (!$knownPairs[$key]) { throw "Unrecorded member in $n. Review the journal." }
            $observed.Add($key,$true)
        }
    }
    $pending = @(foreach ($e in $edges) {
        $key = "$($ids[$e.Group])/$($ids[$e.EmployeeId])"
        if ($knownPairs[$key] -and !$observed[$key]) { throw 'Recorded membership missing. Allow for replication, then check again.' }
        if (!$observed[$key]) { $e }
    })
    if (($observed.Count + $pending.Count) -ne 11 -or $knownPairs.Count -ne $observed.Count) { throw 'Membership journal does not reconcile.' }
    $summary = [pscustomobject]@{UsersToCreate=$newUsers.Count; GroupsToCreate=$newGroups.Count; MembershipsToAdd=$pending.Count; VerifiedExistingMemberships=$observed.Count}
    if (!$Apply -or !($newUsers.Count + $newGroups.Count + $pending.Count)) { $summary; return }
    $summary | Format-List | Out-Host
    if ((Read-Host "Target: $domain. Type BATCH to create the listed changes") -cne 'BATCH') { return }
    Write-Journal 'Started' 'Batch' '' ''
    foreach ($u in $newUsers) {
        $k = $u.EmployeeId
        $body = @{accountEnabled=$false; userPrincipalName=$u.TargetUPN; mailNickname=($u.TargetUPN -split '@')[0]; passwordProfile=@{
            password='Aa7!' + [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(24)); forceChangePasswordNextSignIn=$true
        }}
        foreach ($f in ($fields + 'DisplayName')) { $body[$f] = $u.$f }
        $ids[$k] = (New-MgUser -BodyParameter $body).Id
        Write-Journal 'CreatedUser' $k $u.SourceUserId $ids[$k]
    }
    foreach ($n in $newGroups) {
        $ids[$n] = (New-MgGroup -DisplayName $n -MailNickname $n -SecurityEnabled -MailEnabled:$false -Description 'Acquisition identity lab | target pilot').Id
        Write-Journal 'CreatedGroup' $n $groupSource[$n] $ids[$n]
    }
    foreach ($e in $pending) {
        $gid = $ids[$e.Group]; $uid = $ids[$e.EmployeeId]
        New-MgGroupMemberByRef -GroupId $gid -OdataId "https://graph.microsoft.com/v1.0/directoryObjects/$uid" | Out-Null
        Write-Journal 'AddedMember' $e.Group $uid $gid
    }
    Write-Journal 'Completed' 'Batch' '' ''
    [pscustomobject]@{UsersCreated=$newUsers.Count; GroupsCreated=$newGroups.Count; MembershipsAdded=$pending.Count; Next='Run again without -Apply to verify.'}
} finally { Disconnect-MgGraph | Out-Null }

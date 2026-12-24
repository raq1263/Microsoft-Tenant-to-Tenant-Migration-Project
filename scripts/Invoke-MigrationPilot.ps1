#requires -Version 7.2
# Preview by default. Apply only to the Business Basic lab. Keep the plan and journal private.
[CmdletBinding(DefaultParameterSetName='Preview')]
param(
    [Parameter(Mandatory)][string]$PlanPath,
    [Parameter(Mandatory)][guid]$TargetTenantId,
    [Parameter(ParameterSetName='Apply')][switch]$Apply,
    [Parameter(ParameterSetName='Verify')][switch]$Verify
)
$ErrorActionPreference = 'Stop'
$users = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'user-plan.csv'))
$groups = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'group-plan.csv'))
$pairs = @(Import-Csv -LiteralPath (Join-Path $PlanPath 'membership-plan.csv'))
$pilot = @($users | Where-Object EmployeeId -eq 'LAB-001')
if ($users.Count -ne 10 -or $groups.Count -ne 3 -or $pairs.Count -ne 11 -or $pilot.Count -ne 1) { throw 'Unexpected plan or missing pilot.' }
$u = $pilot[0]
$names = 'LAB-SG-Acquisition','LAB-SG-Finance'
if (!$u.SourceUserId -or $u.TargetUPN -notmatch '^lab\.alex\.morgan@[a-z0-9-]+\.onmicrosoft\.com$' -or
    $u.SourceUPN -notmatch '^lab\.alex\.morgan@[a-z0-9-]+\.onmicrosoft\.com$' -or $u.SourceUPN -eq $u.TargetUPN) { throw 'Check pilot UPN mapping.' }
$links = @($pairs | Where-Object { $_.SourceUserId -eq $u.SourceUserId -or $_.TargetUPN -eq $u.TargetUPN })
if ($links.Count -ne 2) { throw 'Expected two pilot memberships.' }
$sourceIds = @{}
foreach ($n in $names) {
    $g = @($groups | Where-Object TargetDisplayName -eq $n)
    if ($g.Count -ne 1 -or !$g[0].SourceGroupId -or $g[0].MailNickname -ne $n -or $g[0].SecurityEnabled -ne 'True' -or $g[0].MailEnabled -ne 'False') { throw "Invalid group plan: $n" }
    $sourceIds[$n] = $g[0].SourceGroupId
    if (@($links | Where-Object { $_.TargetGroup -eq $n -and $_.SourceGroupId -eq $sourceIds[$n] -and $_.TargetUPN -eq $u.TargetUPN -and $_.SourceUserId -eq $u.SourceUserId }).Count -ne 1) { throw "Check membership: $n" }
}
$log = Join-Path $PlanPath 'pilot-journal.csv'
if ($Apply -and (Test-Path -LiteralPath $log)) { throw 'Pilot journal exists. Use -Verify or review the partial run; do not overwrite it.' }
function Write-Journal($Action,$Key,$SourceId,$TargetId) {
    [pscustomobject]@{Utc=[datetime]::UtcNow.ToString('o'); TenantId=$TargetTenantId; Action=$Action; Key=$Key; SourceId=$SourceId; TargetId=$TargetId} |
        Export-Csv -LiteralPath $log -Append -NoTypeInformation
}
$scopes = if ($Apply) { 'User.Read','User.ReadWrite.All','Group.ReadWrite.All' } else { 'User.Read','User.Read.All','Group.Read.All' }
Connect-MgGraph -TenantId $TargetTenantId -Scopes $scopes -ContextScope Process -NoWelcome
try {
    $org = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id,verifiedDomains').value[0]
    $initial = @($org.verifiedDomains | Where-Object isInitial)
    if ($org.id -ne $TargetTenantId.ToString() -or $initial.Count -ne 1 -or $initial[0].name -ne ($u.TargetUPN -split '@')[1]) { throw 'Tenant or domain mismatch. No changes made.' }
    $ids = @{}
    $fields = 'DisplayName','GivenName','Surname','EmployeeId','Department','JobTitle','UsageLocation'
    if ($Verify) {
        $history = @(Import-Csv -LiteralPath $log)
        if (@($history | Where-Object TenantId -ne $TargetTenantId.ToString()).Count) { throw 'Journal belongs to another tenant.' }
        foreach ($row in $history) { if ($row.Action -in 'CreatedUser','CreatedGroup') { $ids.Add($row.Key,$row.TargetId) } }
        if (!$ids['LAB-001'] -or !$ids[$names[0]] -or !$ids[$names[1]]) { throw 'Incomplete pilot. Review the journal before any further changes.' }
    } else {
        $existing = @(Get-MgUser -All -Property Id,UserPrincipalName,EmployeeId | Where-Object { $_.UserPrincipalName -eq $u.TargetUPN -or $_.EmployeeId -eq 'LAB-001' })
        $matchesFound = @(Get-MgGroup -All -Property Id,DisplayName,MailNickname | Where-Object { $_.DisplayName -in $names -or $_.MailNickname -in $names })
        if ($existing.Count -or $matchesFound.Count) { throw 'Pilot UPN, employee ID, group name or alias already exists. No changes made.' }
        if (!$Apply) {
            [pscustomobject]@{Mode='Preview'; TargetDomain=$initial[0].name; EmployeeId='LAB-001'; Groups=$names -join ', '; Memberships=$links.Count; Conflicts=0; ChangesMade=0}
            return
        }
        if ((Read-Host "Create disabled LAB-001 and two groups in $($initial[0].name)? Type PILOT to proceed") -cne 'PILOT') { return }
        # Reserve a separate execution journal before writing to the directory.
        $stream = [IO.File]::Open((Convert-Path -LiteralPath $PlanPath) + '/pilot-journal.csv','CreateNew','Write'); $stream.Dispose()
        Write-Journal 'Started' 'LAB-001' $u.SourceUserId ''
        $body = @{accountEnabled=$false; userPrincipalName=$u.TargetUPN; mailNickname='lab.alex.morgan'; passwordProfile=@{
            password='Aa7!' + [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(24)); forceChangePasswordNextSignIn=$true
        }}
        foreach ($f in $fields) { $body[$f] = $u.$f }
        $ids['LAB-001'] = (New-MgUser -BodyParameter $body).Id
        Write-Journal 'CreatedUser' 'LAB-001' $u.SourceUserId $ids['LAB-001']
        foreach ($n in $names) {
            $ids[$n] = (New-MgGroup -DisplayName $n -MailNickname $n -SecurityEnabled -MailEnabled:$false -Description 'Acquisition identity lab | target pilot').Id
            Write-Journal 'CreatedGroup' $n $sourceIds[$n] $ids[$n]
        }
        foreach ($n in $names) {
            New-MgGroupMemberByRef -GroupId $ids[$n] -OdataId "https://graph.microsoft.com/v1.0/directoryObjects/$($ids['LAB-001'])" | Out-Null
            Write-Journal 'AddedMember' $n $ids['LAB-001'] $ids[$n]
        }
    }
    # Read back by immutable target IDs, not display names. Allow for directory replication.
    $uid = $ids['LAB-001']
    $properties = $fields + @('Id','UserPrincipalName','AccountEnabled')
    for ($i=0; $i -lt 6; $i++) {
        if ($i) { Start-Sleep -Seconds 5 }
        $actual = Get-MgUser -UserId $uid -Property $properties
        $diff = @($fields | Where-Object { $actual.$_ -ne $u.$_ })
        $direct = @(Get-MgUserMemberOf -UserId $uid -All | ForEach-Object Id)
        $verified = @($names | Where-Object { $ids[$_] -in $direct })
        if (!$diff.Count -and $actual.AccountEnabled -eq $false -and $actual.UserPrincipalName -eq $u.TargetUPN -and $verified.Count -eq 2) { break }
    }
    $pass = !$diff.Count -and $actual.UserPrincipalName -eq $u.TargetUPN -and $actual.AccountEnabled -eq $false -and $verified.Count -eq 2 -and $direct.Count -eq 2
    if ($Apply) { Write-Journal 'Checked' "Passed=$pass" $u.SourceUserId $uid }
    [pscustomobject]@{PilotPassed=$pass; AccountEnabled=$actual.AccountEnabled; AttributeMismatches=$diff.Count; MembershipsVerified=$verified.Count; OtherDirectMemberships=($direct.Count - $verified.Count)}
} finally { Disconnect-MgGraph | Out-Null }

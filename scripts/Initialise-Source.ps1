#requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][guid]$SourceTenantId,
      [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9-]+\.onmicrosoft\.com$')][string]$SourceDomain)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$users = Import-Csv "$root/fixtures/source-users.csv"
$pairs = Import-Csv "$root/fixtures/source-memberships.csv"
$ids = @{}; $groups = @{}; $marker = 'Acquisition identity lab | source fixture v1'
$fields = 'id','employeeId','givenName','surname','department','jobTitle','usageLocation','userType','displayName'
Connect-MgGraph -TenantId $SourceTenantId -Scopes 'User.ReadWrite.All','Group.ReadWrite.All' -ContextScope Process -NoWelcome
try {
    if ((Get-MgContext).TenantId -ne $SourceTenantId.ToString()) { throw 'Wrong tenant. No writes made.' }
    # Check every existing UPN and group before writing. Alex is the source-only anchor.
    foreach ($r in $users) {
        $upn = "$($r.Alias)@$SourceDomain"
        $u = Get-MgUser -Filter "userPrincipalName eq '$upn'" -Property $fields
        if (!$u -and $r.EmployeeId -eq 'LAB-001') { throw "Source anchor missing: $upn. Check tenant, domain and alias." }
        if (!$u) { continue }
        foreach ($p in 'EmployeeId','GivenName','Surname','Department','JobTitle','UsageLocation') {
            if ($u.$p -ne $r.$p) { throw "$upn : $p differs from fixture. Review manually; account not adopted." }
        }
        if ($u.UserType -ne 'Member' -or $u.DisplayName -ne "$($r.GivenName) $($r.Surname)") { throw "Unexpected account: $upn" }
        $ids[$r.EmployeeId] = $u.Id
    }
    foreach ($n in ($pairs.Group | Sort-Object -Unique)) {
        $g = @(Get-MgGroup -Filter "displayName eq '$n'" -Property Id,Description,SecurityEnabled,MailEnabled,GroupTypes)
        if ($g.Count -gt 1 -or ($g.Count -and ($g[0].Description -ne $marker -or !$g[0].SecurityEnabled -or $g[0].MailEnabled -or $g[0].GroupTypes.Count))) { throw "Unrecognised group: $n. No writes made." }
        if ($g.Count) { $groups[$n] = $g[0].Id }
    }
    foreach ($r in $users) {
        if ($ids.ContainsKey($r.EmployeeId)) { continue }
        $userprofile = @{ Password = 'aA1!' + [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(24)); ForceChangePasswordNextSignIn = $true }
        $params = @{ UserPrincipalName = "$($r.Alias)@$SourceDomain"; DisplayName = "$($r.GivenName) $($r.Surname)"; MailNickname = $r.Alias; PasswordProfile = $userprofile; AccountEnabled = $true }
        foreach ($p in 'EmployeeId','GivenName','Surname','Department','JobTitle','UsageLocation') { $params[$p] = $r.$p }
        $ids[$r.EmployeeId] = (New-MgUser @params).Id
    }
    foreach ($n in ($pairs.Group | Sort-Object -Unique)) {
        if (!$groups.ContainsKey($n)) { $groups[$n] = (New-MgGroup -DisplayName $n -Description $marker -MailNickname $n -SecurityEnabled -MailEnabled:$false).Id }
        $expected = @($pairs | Where-Object Group -eq $n | ForEach-Object { $ids[$_.EmployeeId] })
        $actual = @((Get-MgGroupMember -GroupId $groups[$n] -All) | ForEach-Object Id)
        if (@($actual | Where-Object { $_ -notin $expected }).Count) { throw "Unexpected member in $n; no memberships removed. Review before continuing." }
        foreach ($id in $expected) {
            if ($id -notin $actual) { New-MgGroupMemberByRef -GroupId $groups[$n] -OdataId "https://graph.microsoft.com/v1.0/directoryObjects/$id" }
        }
        $observed = @((Get-MgGroupMember -GroupId $groups[$n] -All) | ForEach-Object Id)
        if (Compare-Object $expected $observed) { throw "Membership verification differs for $n. Allow for replication, then rerun." }
        [pscustomobject]@{ Group = $n; VerifiedDirectMembers = $observed.Count }
    }
} finally { Disconnect-MgGraph | Out-Null }

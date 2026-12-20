#requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][guid]$SourceTenantId,
      [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9-]+\.onmicrosoft\.com$')][string]$SourceDomain)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$usersPlan = @(Import-Csv "$root/fixtures/source-users.csv")
$pairsPlan = @(Import-Csv "$root/fixtures/source-memberships.csv")
$props = 'Id','EmployeeId','UserPrincipalName','DisplayName','GivenName','Surname','Department','JobTitle','UsageLocation','AccountEnabled'
$out = Join-Path ([Environment]::GetFolderPath('UserProfile')) ('EntraLab-Private/source-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
Connect-MgGraph -TenantId $SourceTenantId -Scopes 'User.Read.All','Group.Read.All' -ContextScope Process -NoWelcome
try {
    if ((Get-MgContext).TenantId -ne $SourceTenantId.ToString()) { throw 'Incorrect tenant context.' }
    $issues = [Collections.Generic.List[string]]::new()
    $byId = @{}
    $users = @(foreach ($r in $usersPlan) {
        $upn = "$($r.Alias)@$SourceDomain"
        $u = Get-MgUser -Filter "userPrincipalName eq '$upn'" -Property $props
        if (!$u) { $issues.Add("Missing user: $($r.EmployeeId)"); continue }
        $byId[$u.Id] = $r.EmployeeId
        foreach ($p in 'EmployeeId','GivenName','Surname','Department','JobTitle','UsageLocation') {
            if ($u.$p -ne $r.$p) { $issues.Add("Attribute mismatch: $($r.EmployeeId) / $p") }
        }
        $u | Select-Object -Property $props
    })
    $groups = @(foreach ($name in ($pairsPlan.Group | Sort-Object -Unique)) {
        $g = @(Get-MgGroup -Filter "displayName eq '$name'" -Property Id,DisplayName,Description,MailEnabled,SecurityEnabled,GroupTypes)
        if ($g.Count -ne 1 -or $g[0].Description -ne 'Acquisition identity lab | source fixture v1' -or !$g[0].SecurityEnabled -or $g[0].MailEnabled -or $g[0].GroupTypes.Count) {
            $issues.Add("Missing, ambiguous or non-lab group: $name"); continue
        }
        $g[0] | Select-Object Id,DisplayName,Description,MailEnabled,SecurityEnabled
    })
    $members = @(foreach ($g in $groups) {
        foreach ($m in (Get-MgGroupMember -GroupId $g.Id -All)) {
            $key = $byId[$m.Id]; if (!$key) { $key = "UNMATCHED:$($m.Id)" }
            [pscustomobject]@{Group=$g.DisplayName; GroupId=$g.Id; MemberId=$m.Id; FixtureEmployeeId=$key}
        }
    })
    $want = @($pairsPlan | ForEach-Object { "$($_.Group)/$($_.EmployeeId)" })
    $have = @($members | ForEach-Object { "$($_.Group)/$($_.FixtureEmployeeId)" })
    foreach ($k in $want) { if ($k -notin $have) { $issues.Add("Missing membership: $k") } }
    foreach ($k in $have) { if ($k -notin $want) { $issues.Add("Unexpected membership: $k") } }
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $users | Export-Csv "$out/users.csv" -NoTypeInformation
    $groups | Export-Csv "$out/groups.csv" -NoTypeInformation
    $members | Export-Csv "$out/memberships.csv" -NoTypeInformation
    $issues | Set-Content "$out/exceptions.txt"
    [pscustomobject]@{ Users=$users.Count; Groups=$groups.Count; DirectMemberships=$members.Count; Exceptions=$issues.Count; Output=$out } | Format-List
} finally { Disconnect-MgGraph | Out-Null }

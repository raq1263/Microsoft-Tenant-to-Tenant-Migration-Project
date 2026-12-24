#requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourceExport, [Parameter(Mandatory)][guid]$TargetTenantId)
$ErrorActionPreference = 'Stop'
$users = @(Import-Csv -LiteralPath (Join-Path $SourceExport 'users.csv'))
$groups = @(Import-Csv -LiteralPath (Join-Path $SourceExport 'groups.csv'))
if (!$users.Count -or !$groups.Count) { throw 'Empty source inventory. Check the export folder.' }
Connect-MgGraph -TenantId $TargetTenantId -Scopes 'User.Read','User.Read.All','Group.Read.All' -ContextScope Process -NoWelcome
try {
    $org = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id,verifiedDomains').value[0]
    $domain = @($org.verifiedDomains | Where-Object isInitial).name
    if ($org.id -ne $TargetTenantId.ToString() -or !$domain) { throw 'Could not verify target directory and initial domain.' }
    if ($users.UserPrincipalName -like "*@$domain") { throw 'Source and target domains match. Stop and verify the target tenant ID.' }
    $targetUsers = @(Get-MgUser -All -Property Id,UserPrincipalName,EmployeeId)
    $targetGroups = @(Get-MgGroup -All -Property Id,DisplayName,MailNickname)
    $plan = @(foreach ($u in $users) {
        $upn = ($u.UserPrincipalName -split '@')[0] + '@' + $domain
        $reasons = @(if ($upn -in $targetUsers.UserPrincipalName) { 'UPN in use' }; if ($u.EmployeeId -and $u.EmployeeId -in $targetUsers.EmployeeId) { 'Employee ID in use' })
        [pscustomobject]@{ Type='User'; SourceId=$u.Id; ProposedName=$upn; Status=$(if ($reasons.Count) {'Review'} else {'Clear'}); Reason=$reasons -join '; ' }
    }; foreach ($g in $groups) {
        # The source lab fixture uses the same value for group name and alias.
        $name = $g.DisplayName
        $reasons = @(if ($name -in $targetGroups.DisplayName) { 'Group name in use' }; if ($name -in $targetGroups.MailNickname) { 'Group alias in use' })
        [pscustomobject]@{ Type='Group'; SourceId=$g.Id; ProposedName=$name; Status=$(if ($reasons.Count) {'Review'} else {'Clear'}); Reason=$reasons -join '; ' }
    })
    $report = Join-Path $SourceExport ('target-assessment-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.csv')
    $plan | Export-Csv -LiteralPath $report -NoTypeInformation
    [pscustomobject]@{ UsersChecked=$users.Count; GroupsChecked=$groups.Count; ObjectsForReview=@($plan | Where-Object Status -eq 'Review').Count; Report=$report } | Format-List
} finally { Disconnect-MgGraph | Out-Null }

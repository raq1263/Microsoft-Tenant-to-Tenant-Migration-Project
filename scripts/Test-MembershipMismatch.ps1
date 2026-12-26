#requires -Version 7.2
# Negative control: change a private COPY of the expected membership list, never the tenants.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$PlanPath, [Parameter(Mandatory)][guid]$TargetTenantId)
$ErrorActionPreference = 'Stop'
$validator = Join-Path $PSScriptRoot 'Test-MigrationResults.ps1'
if (!(Test-Path -LiteralPath $validator -PathType Leaf)) { throw 'Save this script beside Test-MigrationResults.ps1.' }
$PlanPath = (Resolve-Path -LiteralPath $PlanPath).ProviderPath
$source = Split-Path -Parent $PlanPath
$users = @(Import-Csv -LiteralPath (Join-Path $source 'users.csv'))
$pairs = @(Import-Csv -LiteralPath (Join-Path $source 'memberships.csv'))
$original = @($users | Where-Object EmployeeId -eq 'LAB-002')
$substitute = @($users | Where-Object EmployeeId -eq 'LAB-010')
if ($original.Count -ne 1 -or $substitute.Count -ne 1 -or $pairs.Count -ne 11) { throw 'Unexpected source baseline.' }
$finance = @($pairs | Where-Object Group -eq 'LAB-SG-Finance')
$row = @($finance | Where-Object MemberId -eq $original[0].Id)
if ($finance.Count -ne 3 -or $row.Count -ne 1 -or $substitute[0].Id -in $pairs.MemberId) { throw 'Expected LAB-002 in Finance and LAB-010 in no lab groups.' }
# The validator reads the snapshot from the parent of its journal folder.
$testRoot = Join-Path $source ('negative-control-' + [guid]::NewGuid().ToString('N'))
$testPlan = Join-Path $testRoot 'test-journals'
New-Item -ItemType Directory -Path $testPlan -Force | Out-Null
foreach ($file in 'users.csv','groups.csv') { Copy-Item -LiteralPath (Join-Path $source $file) -Destination $testRoot }
foreach ($file in 'pilot-journal.csv','batch-journal.csv') { Copy-Item -LiteralPath (Join-Path $PlanPath $file) -Destination $testPlan }
$row[0].MemberId = $substitute[0].Id
$row[0].FixtureEmployeeId = 'LAB-010'
$pairs | Export-Csv -LiteralPath (Join-Path $testRoot 'memberships.csv') -NoTypeInformation
& $validator -PlanPath $testPlan -TargetTenantId $TargetTenantId | Out-Null
$result = @(Get-ChildItem -LiteralPath $testPlan -Directory -Filter 'validation-*')
if ($result.Count -ne 1) { throw 'No unique validation output. Do not treat this as a passed test.' }
$errorsFound = @(Import-Csv -LiteralPath (Join-Path $result[0].FullName 'exceptions.csv'))
$missing = "$($row[0].GroupId)/$($substitute[0].Id)"
$extra = "$($row[0].GroupId)/$($original[0].Id)"
$missingOK = @($errorsFound | Where-Object { $_.Type -eq 'Membership' -and $_.ObjectRef -eq $missing -and $_.Detail -eq 'Missing direct membership' }).Count -eq 1
$extraOK = @($errorsFound | Where-Object { $_.Type -eq 'Membership' -and $_.ObjectRef -eq $extra -and $_.Detail -eq 'Unexpected direct membership' }).Count -eq 1
$passed = $missingOK -and $extraOK -and $errorsFound.Count -eq 2
[pscustomobject]@{NegativeTestPassed=$passed; MissingLab010Detected=$missingOK; UnexpectedLab002Detected=$extraOK; Exceptions=$errorsFound.Count} | Format-List
if (!$passed) { Write-Warning "Review private test evidence in $testRoot. Do not change the live accounts to match the test copy." }

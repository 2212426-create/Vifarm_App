$ErrorActionPreference = 'Stop'
$root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'ops\host_runtime.ps1')

function Assert-True([bool]$value, [string]$message) { if (-not $value) { throw "Assertion failed: $message" } }
Assert-True ((Normalize-CommandLine '"D:\\Study\\WebNC\\node.exe" "C:\\app\\server.cjs"') -eq (Normalize-CommandLine 'D:\\Study\\WebNC\\node.exe C:\\app\\server.cjs')) 'quoted Windows command line must normalize'

# Metadata-only fixtures cover the fail-closed branches without touching Firebase.
$health = [pscustomobject]@{ service='vifarm-application-api'; contractVersion=1; projectId='demo'; sourceRevision='rev'; localRuntime=$true; outboxEnabled=$false; runtimeId='rid' }
$missing = [pscustomobject]@{ processId=1; processStartedAt=(Get-Date).ToUniversalTime().ToString('o'); runtimeId='rid'; projectId='demo'; port=8083 }
$result = Test-ManagedApiIdentity -Health $health -State $missing -Revision 'rev' -ProjectId 'demo' -ExpectedOutbox $false -ServiceRoot $root -Port 8083
Assert-True (-not $result.Valid -and $result.Reason -match 'metadata is missing') 'metadata missing must be rejected'

$stale = [pscustomobject]@{ processId=1; processStartedAt=(Get-Date).ToUniversalTime().ToString('o'); runtimeId='rid'; projectId='demo'; port=8083; sourceRevision='old'; contractVersion=1; outboxEnabled=$false; serviceRoot=$root; commandLine='node server.cjs' }
$result = Test-ManagedApiIdentity -Health $health -State $stale -Revision 'rev' -ProjectId 'demo' -ExpectedOutbox $false -ServiceRoot $root -Port 8083
Assert-True (-not $result.Valid -and $result.Reason -match 'sourceRevision') 'old revision must be rejected'

$wrongPort = $stale | Select-Object *
$wrongPort.sourceRevision = 'rev'; $wrongPort.port = 8081
$result = Test-ManagedApiIdentity -Health $health -State $wrongPort -Revision 'rev' -ProjectId 'demo' -ExpectedOutbox $false -ServiceRoot $root -Port 8083
Assert-True (-not $result.Valid -and $result.Reason -match 'port') 'metadata for another port must be rejected'

$validation = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Split-Path -Parent $PSScriptRoot) 'ops\start_vifarm_host.ps1') -ApiPort 8099 -ApiOnly -ValidateOnly 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 0 -and $validation -match 'validation passed') 'empty-port validation path must remain available'
Write-Output 'start_vifarm_host regression checks passed.'

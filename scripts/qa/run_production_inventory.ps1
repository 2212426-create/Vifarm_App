[CmdletBinding()]
param([switch]$ValidateOnly, [switch]$PoliciesOnly, [switch]$PrepareMigration)

# One host-side entrypoint. No Firebase CLI login, gcloud mutation, installation,
# IAM changes, rules publication, data writes or migrations.
$ErrorActionPreference = 'Stop'
$projectId = 'mytiktokclone-f9789'
$repoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$inventory = Join-Path $repoRoot 'services/application-api/src/inventory.cjs'
$outputRoot = Join-Path $repoRoot 'docs/application-recovery/production-inventory'
$runDir = $null

function Save-InventoryJson([string]$Path, $Value) {
  $json = ConvertTo-Json -InputObject $Value -Depth 30
  [IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
}
try {
  $node = (Get-Command node.exe -ErrorAction Stop).Source
  if ($PrepareMigration -and $PoliciesOnly) { throw 'Choose PrepareMigration or PoliciesOnly, not both.' }
  if ($PrepareMigration) { $inventory = Join-Path $repoRoot 'services/application-api/src/prepare-migration.cjs' }
  if (-not (Test-Path -LiteralPath $inventory -PathType Leaf)) { throw 'Inventory implementation missing.' }
  if ($ValidateOnly) {
    & $node --check $inventory
    if ($LASTEXITCODE -ne 0) { throw 'Inventory JavaScript syntax is invalid.' }
    Write-Output 'VALIDATION_OK: syntax checked; no credential access, network or inventory was run.'
    return
  }
  $blocked = @('FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST',
    'FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','STORAGE_EMULATOR_HOST',
    'FIREBASE_DATABASE_URL','FIREBASE_CONFIG','NODE_OPTIONS','NODE_DEBUG','DEBUG')
  foreach ($key in $blocked) {
    if (-not [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable($key))) {
      throw "Conflicting runtime variable is set: $key. No inventory started."
    }
  }
  foreach ($key in @('GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','FIREBASE_PROJECT_ID')) {
    $value = [Environment]::GetEnvironmentVariable($key)
    if ($value -and $value -ne $projectId) { throw "Conflicting project variable: $key. No inventory started." }
  }
  $adcPath = Join-Path $env:APPDATA 'gcloud/application_default_credentials.json'
  if (-not (Test-Path -LiteralPath $adcPath -PathType Leaf)) { throw 'Existing Windows ADC file was not found. No authentication changes were made.' }
  if ($env:GOOGLE_APPLICATION_CREDENTIALS -and [IO.Path]::GetFullPath($env:GOOGLE_APPLICATION_CREDENTIALS) -ne [IO.Path]::GetFullPath($adcPath)) {
    throw 'GOOGLE_APPLICATION_CREDENTIALS overrides Windows ADC. No inventory started.'
  }
  $adc = [IO.File]::ReadAllText($adcPath) | ConvertFrom-Json
  if ($adc.type -ne 'authorized_user') { throw 'Expected existing Windows user ADC; refusing a different credential type.' }
  if ($adc.quota_project_id -and $adc.quota_project_id -ne $projectId) { throw 'ADC quota project differs from the approved Firebase project.' }
  $adc = $null
  $runId = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffZ')
  $runDir = Join-Path $outputRoot $runId
  New-Item -ItemType Directory -Path $runDir -ErrorAction Stop | Out-Null
  $privateDir = $null
  if ($PrepareMigration) {
    $privateDir = Join-Path $repoRoot ".tooling/private-migration/$runId"
    New-Item -ItemType Directory -Path $privateDir -ErrorAction Stop | Out-Null
    # This new directory alone receives a protected ACL. Never alter credential ACLs.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetOwner($identity)
    $acl.SetAccessRuleProtection($true, $false)
    $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $privateDir -AclObject $acl -ErrorAction Stop
    $actual = Get-Acl -LiteralPath $privateDir
    if (-not $actual.AreAccessRulesProtected -or @($actual.Access | Where-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -ne $identity.Value -or $_.AccessControlType -ne 'Allow' }).Count -gt 0) { throw 'Private backup ACL validation failed.' }
  }
  $output = Join-Path $runDir 'inventory.json'
  $metadata = [ordered]@{ projectId=$projectId; mode='READ_ONLY'; runId=$runId; startedAt=(Get-Date).ToUniversalTime().ToString('o'); status='RUNNING'; emulatorExcluded=$true; credentialsSaved=$false }
  Save-InventoryJson (Join-Path $runDir 'run-metadata.json') $metadata
  $start = New-Object Diagnostics.ProcessStartInfo
  $start.FileName = $node
  $start.Arguments = '"' + $inventory + '" "' + $projectId + '" "' + $output + '"'
  if ($PoliciesOnly) { $start.Arguments += ' --policies-only' }
  $start.WorkingDirectory = Join-Path $repoRoot 'services/application-api'
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  # Set only child-process environment; do not modify ADC files or the host profile.
  $start.EnvironmentVariables['GOOGLE_APPLICATION_CREDENTIALS'] = $adcPath
  if ($PrepareMigration) { $start.EnvironmentVariables['VIFARM_PRIVATE_MIGRATION_DIR'] = $privateDir }
  $start.EnvironmentVariables['GCLOUD_PROJECT'] = $projectId
  $start.EnvironmentVariables['GOOGLE_CLOUD_PROJECT'] = $projectId
  $process = New-Object Diagnostics.Process
  $process.StartInfo = $start
  [void]$process.Start()
  # Drain both pipes in memory. Never persist or echo SDK stderr/raw stdout.
  $stdout = $process.StandardOutput.ReadToEndAsync()
  $stderr = $process.StandardError.ReadToEndAsync()
  $finished = $process.WaitForExit(900000)
  if (-not $finished) {
    $process.Kill()
    $process.WaitForExit()
    $metadata.status = 'TIMEOUT_PARTIAL'
  } elseif (Test-Path -LiteralPath $output) {
    $report = [IO.File]::ReadAllText($output) | ConvertFrom-Json
    if ($report.projectId -ne $projectId -or $report.mode -ne 'READ_ONLY') { throw 'Unexpected inventory report identity.' }
    $metadata.status = $report.status
  } else { $metadata.status = 'BLOCKED'; $metadata.reason = 'Inventory could not start; verify installed dependencies and Windows network/ADC access.' }
  $metadata.completedAt = (Get-Date).ToUniversalTime().ToString('o')
  Save-InventoryJson (Join-Path $runDir 'run-metadata.json') $metadata
  Save-InventoryJson (Join-Path $outputRoot 'latest.json') @{runId=$runId; relativePath=$runId; projectId=$projectId; status=$metadata.status}
  $stdout = $null; $stderr = $null; $process.Dispose()
  Write-Output ("Inventory status: {0}. Output: {1}. Production writes: 0." -f $metadata.status,$runDir)
  if ($metadata.status -eq 'BLOCKED' -or $metadata.status -eq 'TIMEOUT_PARTIAL') { exit 2 }
} catch {
  # No raw exception/request body/token enters an artifact or console.
  if ($runDir) {
    Save-InventoryJson (Join-Path $runDir 'launcher-status.json') @{status='BLOCKED';projectId=$projectId;reason='Launcher failed; inspect local runtime configuration without sharing secrets.'}
    Write-Output "Inventory could not complete. Sanitized status saved in $runDir. No production write was attempted."
  } else {
    # Errors before network are our fixed validation messages, never SDK failures.
    $message = $_.Exception.Message
    $allowed = @('Conflicting runtime variable','Conflicting project variable','Existing Windows ADC','GOOGLE_APPLICATION_CREDENTIALS overrides','Expected existing Windows user ADC','ADC quota project differs','Inventory implementation missing','Inventory JavaScript syntax','Choose PrepareMigration')
    if (@($allowed | Where-Object { $message.StartsWith($_) }).Count -gt 0) { Write-Output $message }
    else { Write-Output 'Inventory preflight failed. Verify node.exe and existing Windows ADC are accessible. No credentials were changed.' }
  }
  exit 2
}

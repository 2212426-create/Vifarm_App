function Normalize-CommandLine {
  param([string]$Value)
  if (-not $Value) { return '' }
  $v = $Value.Trim()
  $v = [regex]::Replace($v, '^"([^"]+)"', '$1')
  $v = [regex]::Replace($v, '\s+"([^"]+)"', ' $1')
  return [regex]::Replace($v, '\s+', ' ').ToLowerInvariant()
}

function Get-ProcessFingerprint {
  param([Parameter(Mandatory)][object]$State)
  try {
    $process = Get-Process -Id ([int]$State.processId) -ErrorAction Stop
    $started = [DateTime]::Parse($State.processStartedAt).ToUniversalTime()
    $actual = $process.StartTime.ToUniversalTime()
    $delta = [Math]::Abs(($actual - $started).TotalSeconds)
    if ($delta -gt 2) { return [pscustomobject]@{ Valid = $false; Reason = 'PID was reused; recorded process start time differs.'; Process = $process } }
    if (-not $process.Path -or ([IO.Path]::GetFileName($process.Path) -ine 'node.exe')) {
      return [pscustomobject]@{ Valid = $false; Reason = 'Recorded PID is not a Node.js process.'; Process = $process }
    }
    $commandLine = $null
    try { $commandLine = (Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)" -ErrorAction Stop).CommandLine } catch { }
    if ($State.commandLine -and $commandLine -and (Normalize-CommandLine $commandLine) -ne (Normalize-CommandLine $State.commandLine)) {
      return [pscustomobject]@{ Valid = $false; Reason = 'Recorded PID command line differs; refusing to manage it.'; Process = $process }
    }
    return [pscustomobject]@{ Valid = $true; Reason = ''; Process = $process }
  } catch {
    return [pscustomobject]@{ Valid = $false; Reason = 'Recorded launcher process no longer exists.'; Process = $null }
  }
}

function Test-ManagedApiIdentity {
  param(
    [Parameter(Mandatory)][object]$Health,
    [Parameter(Mandatory)][object]$State,
    [Parameter(Mandatory)][string]$Revision,
    [Parameter(Mandatory)][string]$ProjectId,
    [Parameter(Mandatory)][bool]$ExpectedOutbox,
    [Parameter(Mandatory)][string]$ServiceRoot,
    [Parameter(Mandatory)][int]$Port,
    [int]$ContractVersion = 1
  )
  $required = @('processId','processStartedAt','runtimeId','projectId','port','sourceRevision','contractVersion','outboxEnabled','serviceRoot','commandLine')
  foreach ($key in $required) {
    if (-not $State.PSObject.Properties.Name.Contains($key) -or $null -eq $State.$key -or [string]::IsNullOrWhiteSpace([string]$State.$key)) {
      return [pscustomobject]@{ Valid = $false; Reason = "Runtime metadata is missing '$key'."; Process = $null }
    }
  }
  $checks = @(
    @($Health.service, 'vifarm-application-api', 'health.service'),
    @($Health.contractVersion, $ContractVersion, 'health.contractVersion'),
    @($Health.projectId, $ProjectId, 'health.projectId'),
    @($Health.sourceRevision, $Revision, 'health.sourceRevision'),
    @($Health.localRuntime, $true, 'health.localRuntime'),
    @($Health.outboxEnabled, $ExpectedOutbox, 'health.outboxEnabled'),
    @($State.projectId, $ProjectId, 'state.projectId'),
    @($State.sourceRevision, $Revision, 'state.sourceRevision'),
    @($State.contractVersion, $ContractVersion, 'state.contractVersion'),
    @($State.outboxEnabled, $ExpectedOutbox, 'state.outboxEnabled'),
    @($State.serviceRoot, $ServiceRoot, 'state.serviceRoot'),
    @($State.runtimeId, $Health.runtimeId, 'runtimeId')
  )
  foreach ($check in $checks) {
    if ([string]$check[0] -ne [string]$check[1]) {
      return [pscustomobject]@{ Valid = $false; Reason = "Runtime metadata mismatch at $($check[2]): expected '$($check[1])', got '$($check[0])'."; Process = $null }
    }
  }
  if ([int]$State.port -ne $Port) {
    return [pscustomobject]@{ Valid = $false; Reason = "Runtime metadata belongs to port $($State.port), not $Port."; Process = $null }
  }
  $fingerprint = Get-ProcessFingerprint $State
  if (-not $fingerprint.Valid) { return $fingerprint }
  return [pscustomobject]@{ Valid = $true; Reason = ''; Process = $fingerprint.Process }
}

function Test-LegacyManagedApiIdentity {
  param(
    [Parameter(Mandatory)][object]$Health,
    [Parameter(Mandatory)][object]$State,
    [Parameter(Mandatory)][string]$ProjectId,
    [Parameter(Mandatory)][int]$Port
  )
  foreach ($key in @('processId','processStartedAt','runtimeId','projectId','port')) {
    if (-not $State.PSObject.Properties.Name.Contains($key)) {
      return [pscustomobject]@{ Valid = $false; Reason = "Legacy metadata is missing '$key'."; Process = $null }
    }
  }
  if ([string]$Health.service -ne 'vifarm-application-api' -or [string]$Health.projectId -ne $ProjectId -or [string]$Health.runtimeId -ne [string]$State.runtimeId -or [string]$State.projectId -ne $ProjectId -or [int]$State.port -ne $Port) {
    return [pscustomobject]@{ Valid = $false; Reason = 'Legacy health identity does not match launcher state.'; Process = $null }
  }
  $fingerprint = Get-ProcessFingerprint $State
  if (-not $fingerprint.Valid) { return $fingerprint }
  return [pscustomobject]@{ Valid = $true; Reason = ''; Process = $fingerprint.Process }
}

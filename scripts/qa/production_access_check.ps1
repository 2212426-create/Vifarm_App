param([string]$ProjectId = 'mytiktokclone-f9789')
# Legacy diagnostic: metadata only. Never invoke print-access-token or serialize its output.
$ErrorActionPreference = 'Stop'
$adcPath = Join-Path $env:APPDATA 'gcloud/application_default_credentials.json'
$result = [ordered]@{ projectId=$ProjectId; checkedAt=(Get-Date).ToUniversalTime().ToString('o'); adcExists=$false; adcReadable=$false; quotaProjectMatches=$null; networkTested=$false }
try {
  $result.adcExists = Test-Path -LiteralPath $adcPath -PathType Leaf
  if ($result.adcExists) {
    $adc = [IO.File]::ReadAllText($adcPath) | ConvertFrom-Json
    $result.adcReadable = $true
    $result.quotaProjectMatches = $adc.quota_project_id -eq $ProjectId
    $adc = $null
  }
} catch { $result.adcReadable = $false }
$result | ConvertTo-Json
Write-Output 'For verified project access and sanitized production inventory, use scripts/qa/run_production_inventory.ps1 on the Windows host.'

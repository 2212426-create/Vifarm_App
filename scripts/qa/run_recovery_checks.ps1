param([string]$Flutter = 'flutter', [string]$Firebase = 'firebase')
$ErrorActionPreference = 'Stop'
$taskRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
function Invoke-Check([string]$Program, [string[]]$Arguments) {
  & $Program @Arguments
  if ($LASTEXITCODE -ne 0) { throw "Check failed: $Program $Arguments" }
}
Push-Location $taskRoot
try {
  Invoke-Check 'node' @('--test','services/application-api/test/domain.test.cjs','services/application-api/test/migration.test.cjs')
  Invoke-Check $Firebase @('emulators:exec','--project','demo-vifarm-recovery','--only','auth,firestore,database','node services/application-api/test/emulator.cjs')
  Push-Location apps/mobile-flutter
  try {
    Invoke-Check $Flutter @('pub','get')
    Invoke-Check $Flutter @('analyze')
    Invoke-Check $Flutter @('test')
    Invoke-Check $Flutter @('build','web','--target','lib/main.dart')
    Invoke-Check $Flutter @('build','apk','--debug','--target','lib/main.dart')
  } finally { Pop-Location }
  Push-Location apps/admin-web
  try {
    Invoke-Check 'npm.cmd' @('ci')
    Invoke-Check 'npm.cmd' @('run','lint')
    Invoke-Check 'npm.cmd' @('run','build')
  } finally { Pop-Location }
} finally { Pop-Location }

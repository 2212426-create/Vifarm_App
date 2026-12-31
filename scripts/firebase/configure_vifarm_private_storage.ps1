[CmdletBinding()]
param([switch]$Apply)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'private_storage_acl.ps1')
$workspace=[IO.Path]::GetFullPath(((Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))).TrimEnd('\')
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$expectedSid=([Security.Principal.NTAccount]'KIN\kaito').Translate([Security.Principal.SecurityIdentifier]).Value
if($identity.User.Value -ne $expectedSid){throw 'Run from the existing KIN\kaito Windows host terminal, not the Codex sandbox or another account'}
$principal=New-Object Security.Principal.WindowsPrincipal($identity)
if($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run from the normal unelevated host terminal'}
$storageRoot='C:\Users\kaito\ViFarmPrivateStorage'
if($storageRoot.StartsWith($workspace+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Storage must be outside workspace'}
$leafTrusted=@($expectedSid,'S-1-5-18','S-1-5-32-544')
$installer=([Security.Principal.NTAccount]'NT SERVICE\TrustedInstaller').Translate([Security.Principal.SecurityIdentifier]).Value
$ancestorTrusted=$leafTrusted+@($installer)
Assert-PrivateStorageAncestors $storageRoot $ancestorTrusted
if(Test-Path -LiteralPath $storageRoot){Assert-PrivateStorageLeaf $storageRoot $leafTrusted $expectedSid}
if(-not $Apply){[pscustomobject]@{status='PREFLIGHT_PASS';storageRoot=$storageRoot;hostSid=$expectedSid;exists=(Test-Path -LiteralPath $storageRoot);writes=0}|ConvertTo-Json -Compress;return}
if(-not (Test-Path -LiteralPath $storageRoot)){
  $security=New-Object Security.AccessControl.DirectorySecurity
  $security.SetAccessRuleProtection($true,$false)
  $security.SetOwner([Security.Principal.SecurityIdentifier]::new($expectedSid))
  foreach($sid in $leafTrusted){
    $security.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid),[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))
  }
  # Windows PowerShell/.NET Framework creates the leaf with the protected DACL
  # immediately. No parent ACL is changed and no inherited grant interval.
  [IO.Directory]::CreateDirectory($storageRoot,$security)|Out-Null
}
Assert-PrivateStorageAncestors $storageRoot $ancestorTrusted
Assert-PrivateStorageLeaf $storageRoot $leafTrusted $expectedSid
& (Join-Path $workspace 'scripts\ops\start_vifarm_host.ps1') -ApiPort 8081 -ApiOnly -RestartApi -PrivateStorageProvider local -LocalPrivateStorageDir $storageRoot
$health=Invoke-RestMethod 'http://127.0.0.1:8081/health' -TimeoutSec 8
$ready=Invoke-RestMethod 'http://127.0.0.1:8081/ready' -TimeoutSec 8
$expected=& node (Join-Path $workspace 'services/application-api/src/runtime.cjs') --revision
if($LASTEXITCODE -ne 0 -or $health.service -ne 'vifarm-application-api' -or $health.projectId -ne 'mytiktokclone-f9789' -or $health.contractVersion -ne 1 -or $health.sourceRevision -ne $expected -or $health.privateStorageProvider -ne 'local' -or $health.outboxEnabled -ne $false -or $ready.ready -ne $true){throw 'Private storage runtime verification failed; do not upload'}
& node --test (Join-Path $workspace 'services/application-api/test/private-file-io-isolated.test.cjs')
if($LASTEXITCODE -ne 0){throw 'Isolated file I/O failed; provider is configured but acceptance remains blocked'}
& node (Join-Path $PSScriptRoot 'verify_vifarm_private_storage_readonly.cjs')
if($LASTEXITCODE -ne 0){throw 'Provider configured; authenticated 404 probe unverified. Do not repeat configuration to retry probe'}
[pscustomobject]@{status='LOCAL_PROVIDER_VERIFIED';hostIdentity=$identity.Name;hostSid=$expectedSid;health=$health;ready=$ready;storageRoot=$storageRoot;isolatedFileIo='PASS';authenticatedMissingDocumentProbe=404;businessWrites=0}|ConvertTo-Json -Depth 5

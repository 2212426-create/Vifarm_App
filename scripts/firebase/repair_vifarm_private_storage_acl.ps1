[CmdletBinding()]
param([switch]$Apply,[switch]$RestartApi)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'private_storage_acl.ps1')
if($RestartApi -and -not $Apply){throw '-RestartApi requires -Apply; default mode is read-only'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$hostSid=([Security.Principal.NTAccount]'KIN\kaito').Translate([Security.Principal.SecurityIdentifier]).Value
if($identity.User.Value -ne $hostSid){throw 'Run in the normal KIN\kaito host terminal; sandbox cannot repair this ACL or use host ADC'}
if(([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use the normal unelevated host terminal'}

# Fixed reviewed target. Never creates/removes storage, changes parent ACLs,
# resets a tree, or reads private document contents.
$storageRoot='C:\Users\kaito\ViFarmPrivateStorage'
$sandboxSid=([Security.Principal.NTAccount]'KIN\CodexSandboxUsers').Translate([Security.Principal.SecurityIdentifier]).Value
$trusted=@($hostSid,'S-1-5-18','S-1-5-32-544')
$installerSid=([Security.Principal.NTAccount]'NT SERVICE\TrustedInstaller').Translate([Security.Principal.SecurityIdentifier]).Value
Assert-PrivateStorageAncestors $storageRoot ($trusted+@($installerSid))
$item=Get-Item -LiteralPath $storageRoot -Force -ErrorAction Stop
if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Reviewed storage root must exist and must not be a reparse point'}
$before=Get-Acl -LiteralPath $storageRoot
$alreadySafe=$false
try{Assert-PrivateStorageLeafAcl $before $trusted $hostSid;$alreadySafe=$true}catch{}
$plan=$null
if(-not $alreadySafe){
  $plan=New-PrivateStorageSandboxReadRemovalPlan $before $trusted $hostSid $sandboxSid
  # This repair is only for the currently observed empty directory. If private
  # objects appear, stop for a dedicated descendant ACL review, never /reset /T.
  if(@(Get-ChildItem -LiteralPath $storageRoot -Force -ErrorAction Stop).Count){throw 'Storage is no longer empty; no ACL changed. Review descendant ACLs before a targeted repair'}
}
[pscustomobject]@{status=$(if($alreadySafe){'ALREADY_SAFE'}else{'REPAIR_PREFLIGHT_PASS'});target=$storageRoot;hostSid=$hostSid;removedSid=$(if($plan){$plan.removedSid}else{$null});beforeSddl=$before.GetSecurityDescriptorSddlForm('All');plannedAfterSddl=$(if($plan){$plan.afterSddl}else{$before.GetSecurityDescriptorSddlForm('All')});writes=0}|ConvertTo-Json -Compress|Write-Output
if(-not $Apply){return}
if($plan){
  # Detect changed ACL/owner/target or newly-created data immediately before write.
  Assert-PrivateStorageAncestors $storageRoot ($trusted+@($installerSid))
  $currentItem=Get-Item -LiteralPath $storageRoot -Force
  if(-not $currentItem.PSIsContainer -or ($currentItem.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Storage target changed; no ACL changed'}
  $current=Get-Acl -LiteralPath $storageRoot
  if($current.GetSecurityDescriptorSddlForm('All') -ne $plan.beforeSddl){throw 'Storage ACL changed after planning; no ACL changed'}
  if(@(Get-ChildItem -LiteralPath $storageRoot -Force -ErrorAction Stop).Count){throw 'Storage is no longer empty; no ACL changed'}
  # Mark only the DACL as changed; preserve owner/group/protection and all three
  # existing full-control ACEs. No grant is added, no inheritance reset occurs.
  $current.RemoveAccessRuleSpecific(@($current.Access|Where-Object {$_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $sandboxSid})[0])
  Assert-PrivateStorageLeafAcl $current $trusted $hostSid
  try {
    Set-PrivateStorageDaclOnly $storageRoot $current
  } catch {
    # A failed persistence call is not proof that disk state stayed unchanged.
    # Report a fresh access/owner/group descriptor and hold the API restart.
    $writeError=$_.Exception.Message
    try {
      $observed=Get-Acl -LiteralPath $storageRoot -ErrorAction Stop
      [pscustomobject]@{status='ACL_WRITE_FAILED_OBSERVED';sddl=$observed.GetSecurityDescriptorSddlForm('All');protected=$observed.AreAccessRulesProtected;aces=$observed.Access.Count}|ConvertTo-Json -Compress|Write-Output
    } catch {Write-Output 'ACL_WRITE_FAILED_READBACK_UNAVAILABLE'}
    throw "DACL-only persistence failed; API restart held. $writeError"
  }
}
Assert-PrivateStorageAncestors $storageRoot ($trusted+@($installerSid))
Assert-PrivateStorageLeaf $storageRoot $trusted $hostSid
if($plan -and @(Get-ChildItem -LiteralPath $storageRoot -Force -ErrorAction Stop).Count){throw 'Root ACL repaired but data appeared concurrently; API restart held pending descendant ACL review'}
$after=Get-Acl -LiteralPath $storageRoot
if($after.GetSecurityDescriptorSddlForm('All') -ne $(if($plan){$plan.afterSddl}else{$before.GetSecurityDescriptorSddlForm('All')})){throw 'ACL postcondition differs from the reviewed plan; API restart held'}
[pscustomobject]@{status='ACL_VERIFIED';target=$storageRoot;ownerSid=$after.GetOwner([Security.Principal.SecurityIdentifier]).Value;groupSid=$after.GetGroup([Security.Principal.SecurityIdentifier]).Value;protected=$after.AreAccessRulesProtected;explicitAces=$after.Access.Count;afterSddl=$after.GetSecurityDescriptorSddlForm('All');aclWrites=$(if($plan){1}else{0});writer=$(if($plan){'Directory.SetAccessControl; Access section only'}else{'none; already safe'});auditWriteRequested=$false;businessWrites=0}|ConvertTo-Json -Compress|Write-Output
if(-not $RestartApi){return}
# Separate process preserves launcher exit handling. It alone verifies PID,
# start time and runtime identity before managing the exact API process.
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'scripts\ops\start_vifarm_host.ps1') -ApiOnly -RestartApi -PrivateStorageProvider local -LocalPrivateStorageDir $storageRoot
if($LASTEXITCODE -ne 0){throw 'ACL is repaired; API restart failed. Do not repeat ACL changes; inspect launcher error'}
$expectedRevision=(& node (Join-Path ((Split-Path -Parent (Split-Path -Parent $PSScriptRoot))) 'services/application-api/src/runtime.cjs') --revision|Out-String).Trim()
if($LASTEXITCODE -ne 0 -or -not $expectedRevision){throw 'Could not determine current API revision'}
$health=Invoke-RestMethod 'http://127.0.0.1:8081/health' -TimeoutSec 8
$ready=Invoke-RestMethod 'http://127.0.0.1:8081/ready' -TimeoutSec 8
if($health.ok -ne $true -or $health.service -ne 'vifarm-application-api' -or $health.projectId -ne 'mytiktokclone-f9789' -or $health.contractVersion -ne 1 -or $health.localRuntime -ne $true -or $health.sourceRevision -ne $expectedRevision -or $health.privateStorageProvider -ne 'local' -or $health.outboxEnabled -ne $false -or $health.capabilities.atomicStoreDraft -ne $true -or $health.capabilities.quoteActionPreimages -ne $true -or $ready.ready -ne $true){throw 'API revision/capability/readiness verification failed; browser integration held'}
[pscustomobject]@{status='API_NEW_SOURCE_READY';health=$health;ready=$ready;businessWrites=0}|ConvertTo-Json -Depth 6

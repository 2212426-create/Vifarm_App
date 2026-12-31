$ErrorActionPreference='Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'firebase\private_storage_acl.ps1')
# Exercise Windows persistence as the current unelevated user, only on a fresh
# empty fixture directory inside the workspace. Never touches private storage.
$workspace=[IO.Path]::GetFullPath(((Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))).TrimEnd('\')
$fixture=[IO.Path]::GetFullPath((Join-Path $workspace ('.tooling/dacl-regression-'+[Guid]::NewGuid().ToString('N'))))
if(-not $fixture.StartsWith($workspace+'\.tooling\dacl-regression-',[StringComparison]::OrdinalIgnoreCase)){throw 'Fixture path escaped workspace'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if(([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Regression must run unelevated'}
$sid=$identity.User.Value
$sandboxSid=([Security.Principal.NTAccount]'KIN\CodexSandboxUsers').Translate([Security.Principal.SecurityIdentifier]).Value
$trusted=@($sid,'S-1-5-18','S-1-5-32-544')
if($sandboxSid -in $trusted){throw 'Fixture requires separate owner and sandbox-group SIDs'}
$parent=Split-Path -Parent $fixture
$parentBefore=(Get-Acl -LiteralPath $parent).GetSecurityDescriptorSddlForm('All')
$oldFailed=$false;$oldPrivilege='';$afterOldCount=$null
try {
  [IO.Directory]::CreateDirectory($fixture)|Out-Null
  $original=Get-Acl -LiteralPath $fixture
  if($original.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid){throw 'Fixture was not created with the current user as owner'}
  $group=$original.GetGroup([Security.Principal.SecurityIdentifier]).Value
  $reviewed=[Security.AccessControl.DirectorySecurity]::new()
  $reviewed.SetOwner([Security.Principal.SecurityIdentifier]::new($sid))
  $reviewed.SetGroup([Security.Principal.SecurityIdentifier]::new($group))
  $reviewed.SetAccessRuleProtection($true,$false)
  foreach($principal in $trusted){
    $reviewed.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($principal),[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))
  }
  $reviewed.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sandboxSid),[Security.AccessControl.FileSystemRights]1179817,[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))
  Set-PrivateStorageDaclOnly $fixture $reviewed
  $before=Get-Acl -LiteralPath $fixture
  $plan=New-PrivateStorageSandboxReadRemovalPlan $before $trusted $sid $sandboxSid
  $legacy=Get-Acl -LiteralPath $fixture
  $legacy.RemoveAccessRuleSpecific(@($legacy.Access|Where-Object {$_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $sandboxSid})[0])
  try {Set-Acl -LiteralPath $fixture -AclObject $legacy -ErrorAction Stop}
  catch {
    $oldFailed=$true;$oldPrivilege=$_.Exception.Message
    if($oldPrivilege -notmatch 'SeSecurityPrivilege'){throw}
  }
  # Observe disk even if the old provider failed, do not infer rollback.
  $afterOld=Get-Acl -LiteralPath $fixture
  $afterOldCount=$afterOld.Access.Count
  if($afterOldCount -notin @(3,4)){throw 'Unexpected disk ACL after legacy attempt'}
  Set-PrivateStorageDaclOnly $fixture $plan.Acl
  $after=Get-Acl -LiteralPath $fixture
  Assert-PrivateStorageLeaf $fixture $trusted $sid
  if($after.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid -or $after.GetGroup([Security.Principal.SecurityIdentifier]).Value -ne $group){throw 'Owner/group changed'}
  if($after.GetSecurityDescriptorSddlForm('All') -ne $plan.afterSddl){throw 'DACL-only result differs from exact reviewed descriptor'}
  if((Get-Acl -LiteralPath $parent).GetSecurityDescriptorSddlForm('All') -ne $parentBefore){throw 'Parent ACL changed'}
  if(@(Get-ChildItem -LiteralPath $fixture -Force).Count){throw 'Fixture unexpectedly contains data'}
  [pscustomobject]@{status='DACL_ONLY_WINDOWS_PASS';identity=$identity.Name;unelevated=$true;legacySeSecurityFailureReproduced=$oldFailed;legacyFailure=$oldPrivilege;observedAcesAfterLegacyAttempt=$afterOldCount;finalAces=$after.Access.Count;protected=$after.AreAccessRulesProtected;ownerPreserved=$true;groupPreserved=$true;parentAclPreserved=$true;privateStorageTouched=$false}|ConvertTo-Json -Compress
} finally {
  # No recursive deletion. Only the exact empty fixture created above.
  $resolved=[IO.Path]::GetFullPath($fixture)
  if(-not $resolved.StartsWith($workspace+'\.tooling\dacl-regression-',[StringComparison]::OrdinalIgnoreCase)){throw 'Fixture cleanup target escaped workspace'}
  if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -ErrorAction Stop}
}

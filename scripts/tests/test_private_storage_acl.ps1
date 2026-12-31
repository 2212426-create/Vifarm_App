$ErrorActionPreference='Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'firebase\private_storage_acl.ps1')
$trusted=@('S-1-5-18','S-1-5-32-544','S-1-5-21-1-2-3-1001')
function Rule([int64]$Rights,[string]$Propagation='None',[bool]$Inherited=$false){
  [pscustomobject]@{IdentityReference=[Security.Principal.SecurityIdentifier]::new('S-1-1-0');FileSystemRights=$Rights;AccessControlType=[Security.AccessControl.AccessControlType]::Allow;IsInherited=$Inherited;InheritanceFlags=[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit';PropagationFlags=[Security.AccessControl.PropagationFlags]$Propagation}
}
function Check([string]$Name,$Rule,[bool]$Blocked,[switch]$Leaf){
  $actual=@(Get-PrivateStorageAclRisks ([pscustomobject]@{Access=@($Rule)}) $trusted -Leaf:$Leaf).Count -gt 0
  if($actual -ne $Blocked){throw "ACL regression failed: $Name"}
}
Check 'Windows ancestor read/traverse is legitimate' (Rule 1179817) $false
Check 'inherit-only generic modify is not effective on parent' (Rule -536805376 'InheritOnly') $false
Check 'create sibling directory is not delete-child' (Rule 4) $false
Check 'direct modify permits ancestor rename' (Rule 197055) $true
Check 'inherited modify remains effective' (Rule 197055 'None' $true) $true
Check 'delete child defeats a protected leaf' (Rule 64) $true
Check 'write DACL permits takeover' (Rule 262144) $true
Check 'write owner permits takeover' (Rule 524288) $true
Check 'generic all is expanded' (Rule 268435456) $true
Check 'generic write can manipulate ancestor metadata' (Rule 1073741824) $true
Check 'dedicated leaf forbids outsider read' (Rule 1179817) $true -Leaf
Check 'read attributes alone is legitimate on an ancestor' (Rule 128) $false
Check 'signed generic delete applies unless inherit-only' (Rule -536805376) $true

# Native security descriptors remain entirely in memory: no private directory,
# credential, process or ACL is changed by these regression cases.
$fixtureOwner=([Security.Principal.NTAccount]'KIN\kaito').Translate([Security.Principal.SecurityIdentifier]).Value
$fixtureSandbox=([Security.Principal.NTAccount]'KIN\CodexSandboxUsers').Translate([Security.Principal.SecurityIdentifier]).Value
$fixtureTrusted=@($fixtureOwner,'S-1-5-18','S-1-5-32-544')
$script:descriptorCases=0
function FixtureAcl {
  $acl=[Security.AccessControl.DirectorySecurity]::new()
  $acl.SetOwner([Security.Principal.SecurityIdentifier]::new($fixtureOwner))
  $acl.SetAccessRuleProtection($true,$false)
  foreach($sid in $fixtureTrusted){
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid),[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))
  }
  return $acl
}
function ExtraGrant($Acl,[string]$Sid=$fixtureSandbox,[int64]$Rights=1179817L,[string]$Propagation='None',[string]$Type='Allow') {
  $Acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($Sid),[Security.AccessControl.FileSystemRights]$Rights,[Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',[Security.AccessControl.PropagationFlags]$Propagation,[Security.AccessControl.AccessControlType]$Type))
}
function DescriptorCheck([string]$Name,[scriptblock]$Body){& $Body;$script:descriptorCases++}
function MustReject([scriptblock]$Body,[string]$Message){
  $rejected=$false
  try{& $Body|Out-Null}catch{if($_.Exception.Message -notmatch $Message){throw};$rejected=$true}
  if(-not $rejected){throw 'Expected ACL operation to be rejected'}
}
DescriptorCheck 'three exact principals are accepted' {
  Assert-PrivateStorageLeafAcl (FixtureAcl) $fixtureTrusted $fixtureOwner
}
DescriptorCheck 'real sandbox RX ACE is rejected with SID and access mask' {
  $acl=FixtureAcl;ExtraGrant $acl
  $rejected=$false
  try{Assert-PrivateStorageLeafAcl $acl $fixtureTrusted $fixtureOwner}catch{
    if($_.Exception.Message -notlike "*$fixtureSandbox*" -or $_.Exception.Message -notlike '*1179817*' -or $_.Exception.Message -notlike '*untrusted-leaf-access*'){throw}
    $rejected=$true
  }
  if(-not $rejected){throw 'Untrusted read was accepted'}
}
DescriptorCheck 'plan removes only exact sandbox RX and preserves source ACL' {
  $acl=FixtureAcl;ExtraGrant $acl
  $before=$acl.GetSecurityDescriptorSddlForm('All')
  $plan=New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox
  if($acl.GetSecurityDescriptorSddlForm('All') -ne $before -or $acl.Access.Count -ne 4){throw 'Plan mutated original descriptor'}
  Assert-PrivateStorageLeafAcl $plan.Acl $fixtureTrusted $fixtureOwner
  if($plan.Acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $fixtureOwner -or $plan.Acl.Access.Count -ne 3 -or $plan.removedSid -ne $fixtureSandbox){throw 'Plan changed trusted owner or principals'}
}
DescriptorCheck 'write-capable sandbox ACE is outside narrow repair' {
  $acl=FixtureAcl;ExtraGrant $acl -Rights 2032127
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'differs from the reviewed'
}
DescriptorCheck 'Everyone is never accepted or removed by sandbox repair' {
  $acl=FixtureAcl;ExtraGrant $acl -Sid 'S-1-1-0'
  MustReject {Assert-PrivateStorageLeafAcl $acl $fixtureTrusted $fixtureOwner} 'untrusted access'
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'one exact sandbox'
}
DescriptorCheck 'deny ACE does not masquerade as the reviewed read grant' {
  $acl=FixtureAcl;ExtraGrant $acl -Type Deny
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'differs from the reviewed'
}
DescriptorCheck 'inherit-only ACE does not meet exact leaf policy' {
  $acl=FixtureAcl;ExtraGrant $acl -Propagation InheritOnly
  MustReject {Assert-PrivateStorageLeafAcl $acl $fixtureTrusted $fixtureOwner} 'exactly three'
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'differs from the reviewed'
}
DescriptorCheck 'unprotected DACL is never repaired implicitly' {
  $acl=FixtureAcl;ExtraGrant $acl;$acl.SetAccessRuleProtection($false,$true)
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'protected host-owned'
}
DescriptorCheck 'different owner is rejected rather than changed' {
  $acl=FixtureAcl;ExtraGrant $acl;$acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-18'))
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'protected host-owned'
}
DescriptorCheck 'additional outsiders prevent narrow repair' {
  $acl=FixtureAcl;ExtraGrant $acl;ExtraGrant $acl -Sid 'S-1-1-0'
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'exactly three trusted'
}
DescriptorCheck 'sandbox SID cannot be included among trusted principals' {
  $acl=FixtureAcl;ExtraGrant $acl
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl ($fixtureTrusted+@($fixtureSandbox)) $fixtureOwner $fixtureSandbox} 'exactly three trusted'
}
DescriptorCheck 'safe retry needs no second removal plan' {
  $acl=FixtureAcl
  Assert-PrivateStorageLeafAcl $acl $fixtureTrusted $fixtureOwner
  MustReject {New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox} 'exactly three trusted'
}
DescriptorCheck 'DACL-only persistence descriptor never marks Audit owner or group modified' {
  $acl=FixtureAcl;ExtraGrant $acl
  $plan=New-PrivateStorageSandboxReadRemovalPlan $acl $fixtureTrusted $fixtureOwner $fixtureSandbox
  $descriptor=New-PrivateStorageDaclOnlyDescriptor $plan.Acl
  $binding=[Reflection.BindingFlags]'Instance, NonPublic'
  $type=[Security.AccessControl.ObjectSecurity]
  $type.GetMethod('ReadLock',$binding).Invoke($descriptor,@())|Out-Null
  try {
    foreach($name in @('OwnerModified','GroupModified','AuditRulesModified')){
      if($type.GetProperty($name,$binding).GetValue($descriptor,$null)){throw "Unexpected persistence section: $name"}
    }
    if(-not $type.GetProperty('AccessRulesModified',$binding).GetValue($descriptor,$null)){throw 'DACL was not marked for persistence'}
  } finally {$type.GetMethod('ReadUnlock',$binding).Invoke($descriptor,@())|Out-Null}
  if(-not $descriptor.AreAccessRulesProtected -or $descriptor.GetSecurityDescriptorSddlForm('Access') -ne $plan.Acl.GetSecurityDescriptorSddlForm('Access')){throw 'DACL/protection differs after section filtering'}
}
[pscustomobject]@{status='ACL_REGRESSION_PASS';cases=(13+$script:descriptorCases);filesystemWrites=0}|ConvertTo-Json -Compress

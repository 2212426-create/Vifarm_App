function Convert-PrivateStorageRights([int64]$Rights) {
  $mask=$Rights -band 4294967295L
  if($mask -band 268435456L){$mask=$mask -bor 2032127L}
  if($mask -band 1073741824L){$mask=$mask -bor 1179926L}
  if($mask -band 2147483648L){$mask=$mask -bor 1179785L}
  if($mask -band 536870912L){$mask=$mask -bor 1179808L}
  return ($mask -band 16777215L)
}
function Get-PrivateStorageAclRisks($Acl,[string[]]$Trusted,[switch]$Leaf) {
  foreach($rule in $Acl.Access){
    # Inherit-only does not apply to this existing ancestor. The new leaf has
    # a protected DACL and does not inherit ancestor grants.
    if(($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0){continue}
    if($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow){continue}
    $sid=$rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value
    if($sid -in $Trusted){continue}
    $rights=Convert-PrivateStorageRights ([int64]$rule.FileSystemRights)
    # DELETE, DELETE_CHILD, WRITE_DAC, WRITE_OWNER plus file/data/attribute
    # writes that could manipulate an ancestor or its reparse metadata.
    # Create-sibling-directory alone (AppendData = 4) remains legitimate.
    $danger=852306L
    if($Leaf){$danger=2032127L}
    if($rights -band $danger){[pscustomobject]@{sid=$sid;rights=$rights;inherited=$rule.IsInherited;inheritance=$rule.InheritanceFlags.ToString();propagation=$rule.PropagationFlags.ToString();reason=$(if($Leaf){'untrusted-leaf-access'}else{'ancestor-takeover-or-delete'})}}
  }
}
function Assert-PrivateStorageAncestors([string]$Target,[string[]]$Trusted) {
  $cursor=Split-Path -Parent $Target
  while($cursor){
    $item=Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
    if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe storage ancestor: $cursor"}
    $acl=Get-Acl -LiteralPath $cursor -ErrorAction Stop
    $descriptor=[Security.AccessControl.RawSecurityDescriptor]::new($acl.GetSecurityDescriptorBinaryForm(),0)
    if($null -eq $descriptor.DiscretionaryAcl){throw "Null DACL on storage ancestor: $cursor"}
    $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if($owner -notin $Trusted){throw "Untrusted ancestor owner: $cursor ($owner)"}
    $risks=@(Get-PrivateStorageAclRisks $acl $Trusted)
    if($risks.Count){throw "Unsafe ancestor ACL: $cursor $($risks|ConvertTo-Json -Compress)"}
    $parent=Split-Path -Parent $cursor
    if($parent -eq $cursor){break};$cursor=$parent
  }
}
function Assert-PrivateStorageLeafAcl($Acl,[string[]]$Trusted,[string]$OwnerSid) {
  if(-not $Acl.AreAccessRulesProtected -or $Acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $OwnerSid){throw 'Storage requires a protected DACL owned by the host user'}
  $risks=@(Get-PrivateStorageAclRisks $Acl $Trusted -Leaf)
  if($risks.Count){throw "Storage leaf grants untrusted access: $($risks|ConvertTo-Json -Compress)"}
  # Exact DACL avoids incorrectly treating deny-only token groups as grants.
  if($Acl.Access.Count -ne 3){throw 'Storage must contain exactly three explicit full-control ACEs'}
  foreach($sid in $Trusted){
    $rules=@($Acl.Access|Where-Object {$_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $sid})
    if($rules.Count -ne 1){throw 'Missing dedicated storage principal'}
    $rule=$rules[0]
    if($rule.AccessControlType -ne 'Allow' -or $rule.IsInherited -or [int64]$rule.FileSystemRights -ne 2032127L -or $rule.InheritanceFlags -ne 'ContainerInherit, ObjectInherit' -or $rule.PropagationFlags -ne 'None'){throw 'Unexpected dedicated storage ACE'}
  }
}
function Assert-PrivateStorageLeaf([string]$Target,[string[]]$Trusted,[string]$OwnerSid) {
  $item=Get-Item -LiteralPath $Target -Force -ErrorAction Stop
  if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Storage leaf is not a real directory'}
  Assert-PrivateStorageLeafAcl (Get-Acl -LiteralPath $Target -ErrorAction Stop) $Trusted $OwnerSid
}
function New-PrivateStorageSandboxReadRemovalPlan($Acl,[string[]]$Trusted,[string]$OwnerSid,[string]$SandboxSid) {
  # Pure in-memory plan. Never writes a filesystem ACL or expands trust.
  if($SandboxSid -in $Trusted -or $Acl.Access.Count -ne 4){throw 'Repair requires exactly three trusted ACEs plus one sandbox read ACE'}
  if(-not $Acl.AreAccessRulesProtected -or $Acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $OwnerSid){throw 'Repair requires the existing protected host-owned DACL'}
  $grants=@($Acl.Access|Where-Object {$_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq $SandboxSid})
  if($grants.Count -ne 1){throw 'Repair requires one exact sandbox read ACE'}
  $grant=$grants[0]
  if($grant.AccessControlType -ne 'Allow' -or $grant.IsInherited -or [int64]$grant.FileSystemRights -ne 1179817L -or $grant.InheritanceFlags -ne 'ContainerInherit, ObjectInherit' -or $grant.PropagationFlags -ne 'None'){throw 'Sandbox ACE differs from the reviewed read-only grant; no repair planned'}
  $planned=[Security.AccessControl.DirectorySecurity]::new()
  $planned.SetSecurityDescriptorBinaryForm($Acl.GetSecurityDescriptorBinaryForm())
  $planned.RemoveAccessRuleSpecific($grant)
  Assert-PrivateStorageLeafAcl $planned $Trusted $OwnerSid
  [pscustomobject]@{Acl=$planned;removedSid=$SandboxSid;removedRights=1179817L;beforeSddl=$Acl.GetSecurityDescriptorSddlForm('All');afterSddl=$planned.GetSecurityDescriptorSddlForm('All')}
}
function New-PrivateStorageDaclOnlyDescriptor($Acl) {
  # Windows PowerShell Set-Acl rehydrates a descriptor with sections=All.
  # Persist a fresh descriptor directly through .NET instead. Only Access is
  # marked modified; owner/group/Audit are never requested for persistence.
  $descriptor=[Security.AccessControl.DirectorySecurity]::new()
  $descriptor.SetSecurityDescriptorBinaryForm($Acl.GetSecurityDescriptorBinaryForm(),[Security.AccessControl.AccessControlSections]::Access)
  return $descriptor
}
function Set-PrivateStorageDaclOnly([string]$Target,$Acl) {
  # Caller must perform path/owner/preimage/empty-directory policy checks first.
  # Do not replace this with Set-Acl: its provider may request SACL privileges.
  $descriptor=New-PrivateStorageDaclOnlyDescriptor $Acl
  [IO.Directory]::SetAccessControl($Target,$descriptor)
}

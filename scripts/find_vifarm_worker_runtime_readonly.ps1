[CmdletBinding()]
param([string[]]$Roots=@())
$ErrorActionPreference='Stop'
if(-not $Roots.Count){
  $profileRoot=[Environment]::GetFolderPath('UserProfile')
  if(-not $profileRoot){$profileRoot=$env:USERPROFILE}
  if(-not $profileRoot -and $PSScriptRoot -match '^([A-Za-z]:\\Users\\[^\\]+)\\'){$profileRoot=$Matches[1]}
  if(-not $profileRoot){throw 'User profile path is unavailable. Supply explicit -Roots; no search was started.'}
  $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  $Roots=@('D:\ViFarm-Research','D:\Vifarm_App','D:\Study\DACN\Vifarm_App',
    (Join-Path $profileRoot 'Downloads'),(Join-Path $profileRoot 'Documents'),
    (Join-Path $profileRoot 'Desktop'),(Join-Path $profileRoot '.config'),
    (Join-Path $profileRoot 'AppData\Local\ViFarm'),(Join-Path $profileRoot 'ViFarmReleaseEvidence'),
    ('C:\$Recycle.Bin\'+$sid),('D:\$Recycle.Bin\'+$sid))
}
$queue=New-Object 'Collections.Generic.Queue[string]'
$visited=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$skip=@('node_modules','.git','.dart_tool','.venv','venv','site-packages','pub-cache','flutter','gradle','build','__pycache__')
$found=New-Object Collections.Generic.List[object]
$denied=New-Object Collections.Generic.List[string]
$missing=New-Object Collections.Generic.List[string]
foreach($rootPath in $Roots){
  try{if(Test-Path -LiteralPath $rootPath){$queue.Enqueue([IO.Path]::GetFullPath($rootPath))}else{$missing.Add($rootPath)}}catch{$denied.Add($rootPath)}
}
while($queue.Count){
  $directory=$queue.Dequeue()
  if(-not $visited.Add($directory)){continue}
  try{$entries=[IO.Directory]::GetFileSystemEntries($directory)}catch{$denied.Add($directory);continue}
  foreach($entry in $entries){
    try{
      $attributes=[IO.File]::GetAttributes($entry)
      if(($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}
      $name=[IO.Path]::GetFileName($entry)
      if(($attributes -band [IO.FileAttributes]::Directory) -ne 0){
        if($name -notin $skip){$queue.Enqueue($entry)}
      }elseif($name -like 'coordinator.db*' -or $name -eq 'dynamic_protected_cache.json' -or $name -eq 'firebase_worker_status.json' -or $name -like '*gallery*manifest*.json'){
        $info=Get-Item -LiteralPath $entry
        $found.Add([pscustomobject]@{path=$info.FullName;bytes=$info.Length;modifiedUtc=$info.LastWriteTimeUtc.ToString('o')})
      }
    }catch{$denied.Add($entry)}
  }
}
[pscustomobject]@{status='READ_ONLY_SEARCH_COMPLETED';identity=[Security.Principal.WindowsIdentity]::GetCurrent().Name;roots=$Roots;candidates=@($found.ToArray());unreadable=@($denied.ToArray());absentRoots=@($missing.ToArray());reparsePointsFollowed=$false;databaseCreated=$false;indexRebuilt=$false;mediaRead=$false;writes=0}|ConvertTo-Json -Depth 6

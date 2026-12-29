param(
  [Parameter(Mandatory)] [int] $ParentPid,
  [Parameter(Mandatory)] [string] $ZipPath,
  [Parameter(Mandatory)] [string] $AppPath,
  [Parameter(Mandatory)] [string] $Sha256
)

$ErrorActionPreference = 'Stop'
$appDir = [IO.Path]::GetDirectoryName($AppPath)
$work = Join-Path $appDir ('.vkssh-update-' + [Guid]::NewGuid().ToString('N'))
$log = Join-Path ([IO.Path]::GetTempPath()) 'vkssh-portable-update.log'
$files = [Collections.Generic.List[object]]::new()
$instance = $null
$failure = $null
$rollbackFailed = $false

function Get-Destination([string] $relative) {
  $path = $appDir
  foreach ($piece in ($relative -split '[/\\]')) {
    $path = Join-Path $path $piece
    $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
      throw "Cannot replace files through a linked path ($path)."
    }
  }
  return $path
}

try {
  $parent = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue
  if ($parent) { Wait-Process -InputObject $parent -Timeout 60 }

  $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash
  if ($hash -ne $Sha256) { throw 'The downloaded ZIP does not match the release checksum.' }

  $stage = Join-Path $work 'stage'
  [void][IO.Directory]::CreateDirectory($work)
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $stage)
  $bundle = Join-Path $stage ([IO.Path]::GetFileNameWithoutExtension($ZipPath))
  foreach ($required in @('vkssh.exe', 'deskcore.dll', 'flutter_windows.dll', 'data/app.so', 'data/icudtl.dat')) {
    if (-not [IO.File]::Exists((Join-Path $bundle $required))) {
      throw "The downloaded ZIP is missing $required."
    }
  }

  # Reserve the same single-instance mutex as the Windows runner while replacing files.
  $created = $false
  $instance = [Threading.Mutex]::new($false, 'Local\vkssh.single_instance.v1', [ref]$created)
  if (-not $created) { throw 'Close vkssh before retrying the portable update.' }

  # Remove the old EXE first and put the new EXE in place last.
  $exe = Get-Item -LiteralPath (Join-Path $bundle 'vkssh.exe')
  $sources = @($exe) + @(Get-ChildItem -LiteralPath $bundle -File -Recurse -Force |
    Where-Object { $_.FullName -ne $exe.FullName })
  foreach ($source in $sources) {
    $relative = $source.FullName.Substring($bundle.Length + 1)
    $target = if ($relative -eq 'vkssh.exe') { [IO.Path]::GetFileName($AppPath) } else { $relative }
    $destination = Get-Destination $target
    $files.Add([pscustomobject]@{
      Source = $source.FullName
      Destination = $destination
      Backup = Join-Path (Join-Path $work 'backup') $relative
      BackedUp = $false
      Replaced = $false
    })
  }
  foreach ($file in $files) {
    if ([IO.File]::Exists($file.Destination)) {
      [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file.Backup))
      [IO.File]::Move($file.Destination, $file.Backup)
      $file.BackedUp = $true
    }
  }
  for ($i = $files.Count - 1; $i -ge 0; $i--) {
    $file = $files[$i]
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file.Destination))
    [IO.File]::Move($file.Source, $file.Destination)
    $file.Replaced = $true
  }
  'Portable update completed.' | Set-Content -LiteralPath $log -ErrorAction SilentlyContinue
} catch {
  $failure = $_.Exception.Message
  $failure | Set-Content -LiteralPath $log -ErrorAction SilentlyContinue
  for ($i = $files.Count - 1; $i -ge 0; $i--) {
    $file = $files[$i]
    try {
      if ($file.Replaced) { [IO.File]::Delete($file.Destination) }
      if ($file.BackedUp) { [IO.File]::Move($file.Backup, $file.Destination) }
    } catch {
      $rollbackFailed = $true
      $_.Exception.Message | Add-Content -LiteralPath $log -ErrorAction SilentlyContinue
    }
  }
} finally {
  if ($instance) { $instance.Dispose() }
  if (-not $rollbackFailed) {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  }
  $downloadDir = [IO.Path]::GetDirectoryName($ZipPath)
  if ($downloadDir -eq $PSScriptRoot) {
    Remove-Item -LiteralPath $ZipPath, $PSCommandPath -Force -ErrorAction SilentlyContinue
    try { [IO.Directory]::Delete($downloadDir) } catch { }
  }
}

if ($rollbackFailed) {
  "Portable update backup retained in $work" | Add-Content -LiteralPath $log -ErrorAction SilentlyContinue
  exit 1
}

$env:VKSSH_PORTABLE_UPDATE_ERROR = $failure
Start-Process -FilePath $AppPath -WorkingDirectory $appDir
if ($failure) { exit 1 }

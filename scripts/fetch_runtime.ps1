# Fills an empty runtime\gen1recomp (git clone without submodules, or GitHub
# "Download ZIP") with the pinned Gen1Recomp commit.
$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Runtime = Join-Path $Root "runtime\gen1recomp"
$Marker = Join-Path $Runtime "src\core\GameVersion.lua"
$Flag = Join-Path $Runtime ".fetching"
if (Test-Path -LiteralPath $Marker) { exit 0 }

if ((Test-Path -LiteralPath $Runtime) -and (Get-ChildItem -LiteralPath $Runtime -Force | Select-Object -First 1)) {
  if (Test-Path -LiteralPath $Flag) {
    # An earlier download that did not finish.
    Write-Host "Clearing an unfinished download..."
    Remove-Item -LiteralPath $Runtime -Recurse -Force
  } else {
    throw "runtime\gen1recomp is incomplete but not empty. Delete it and start again."
  }
}

# Write one file of the archive.
function Expand-Entry($entry, $target) {
  $dir = $target.Substring(0, $target.LastIndexOf("\"))
  if (-not [IO.Directory]::Exists($dir)) { [IO.Directory]::CreateDirectory($dir) | Out-Null }
  $src = $entry.Open()
  try {
    $dst = [IO.File]::Create($target)
    try { $src.CopyTo($dst) } finally { $dst.Dispose() }
  } finally { $src.Dispose() }
}

Write-Host "Downloading the Gen1Recomp runtime (first run only)..."
if ((Test-Path -LiteralPath (Join-Path $Root ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)) {
  & git -C $Root submodule update --init --recursive
  if ($LASTEXITCODE -ne 0) { throw "git submodule update failed." }
} else {
  $pin = Get-Content -LiteralPath (Join-Path $Root ".github\runtime-upstream.json") -Raw | ConvertFrom-Json
  $download = Join-Path $Root "runtime\.download"
  $zip = Join-Path $download "gen1recomp.zip"
  if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
  New-Item -ItemType Directory -Force -Path $download | Out-Null
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $ProgressPreference = "SilentlyContinue"
  Invoke-WebRequest -UseBasicParsing -OutFile $zip `
    "https://codeload.github.com/$($pin.repository)/zip/$($pin.integratedCommit)"

  # Unpacked file by file, straight into runtime\gen1recomp. Expand-Archive
  # unpacks into a folder named after the whole commit id first, which takes
  # paths past the 260 characters Windows allows from an ordinary folder.
  Write-Host "Unpacking (about 12,000 files, this can take a few minutes; leave this window open)..."
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  New-Item -ItemType Directory -Force -Path $Runtime | Out-Null
  Set-Content -LiteralPath $Flag -Value "download in progress"
  $skipped = 0
  $done = 0
  $tooLong = $null
  $markerEntry = $null
  $archive = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    foreach ($entry in $archive.Entries) {
      $name = $entry.FullName.Replace("\", "/")
      $cut = $name.IndexOf("/")
      if ($cut -lt 0) { continue }
      $rel = $name.Substring($cut + 1)                       # without the archive's top folder
      if ($rel -eq "" -or $rel.EndsWith("/")) { continue }   # folders are made with their files
      if ($rel.StartsWith("/") -or ("/" + $rel + "/").Contains("/../")) { continue }
      $target = $Runtime + "\" + $rel.Replace("/", "\")
      if ($target.Length -gt 259 -or $target.LastIndexOf("\") -gt 247) {
        # Only the phone build files under mobile\ have names this long, and
        # the editor does not use them.
        if (-not $rel.StartsWith("mobile/")) { $tooLong = $rel }
        $skipped++
        continue
      }
      if ($rel -eq "src/core/GameVersion.lua") { $markerEntry = $entry; continue }
      Expand-Entry $entry $target
      $done++
      if ($done % 2000 -eq 0) { Write-Host "  $done files..." }
    }
    if ($tooLong) {
      throw "This folder's path is too long for Windows to unpack the runtime into. Move the editor to a short path such as C:\Gen1RecompEditor and start it again."
    }
    # Last, so a download that stops halfway is never taken for a whole one.
    if ($markerEntry) { Expand-Entry $markerEntry $Marker }
  } finally {
    $archive.Dispose()
  }
  if ($skipped -gt 0) {
    Write-Host "Left out $skipped phone build files whose paths are too long for this folder (the editor does not use them)."
  }
  Remove-Item -LiteralPath $Flag -Force
  Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue
}

if (-not (Test-Path -LiteralPath $Marker)) { throw "Downloaded runtime is missing src\core\GameVersion.lua." }
Write-Host "Gen1Recomp runtime ready."

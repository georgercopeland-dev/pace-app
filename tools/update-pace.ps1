<#
  update-pace.ps1  -  fetch the newest Pace build from GitHub, ready for Sideloadly.

  One-time setup (free):
    1. Install the GitHub CLI:   winget install --id GitHub.cli
    2. Sign in:                  gh auth login
  Then run:  powershell -ExecutionPolicy Bypass -File tools\update-pace.ps1 -Repo <your-user>/<repo>

  It downloads the latest successful "Build unsigned IPA" run into %USERPROFILE%\Pace,
  then opens Sideloadly if it is installed. Sideloadly's auto-refresh keeps the app
  signed every few days after that, as long as this PC is on and on the same Wi-Fi.
#>
param(
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$OutDir = "$env:USERPROFILE\Pace"
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Error "GitHub CLI not found. Install it with: winget install --id GitHub.cli"
}

Write-Host "Finding the newest successful build in $Repo ..."
$runId = gh run list --repo $Repo --workflow "build-ipa.yml" --status success --limit 1 --json databaseId --jq ".[0].databaseId"
if (-not $runId) { Write-Error "No successful build found. Open the repo's Actions tab and run 'Build unsigned IPA'." }

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$tmp = Join-Path $OutDir "download"
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }

gh run download $runId --repo $Repo --name "PaceApp-unsigned-ipa" --dir $tmp
$ipa = Get-ChildItem -Path $tmp -Filter *.ipa -Recurse | Select-Object -First 1
if (-not $ipa) { Write-Error "The build had no IPA in it." }

$dest = Join-Path $OutDir "PaceApp.ipa"
Copy-Item $ipa.FullName $dest -Force
Remove-Item -Recurse -Force $tmp
Write-Host "Saved $dest (build $runId)."

$sideloadly = @(
    "$env:LOCALAPPDATA\Sideloadly\sideloadly.exe",
    "${env:ProgramFiles}\Sideloadly\sideloadly.exe",
    "${env:ProgramFiles(x86)}\Sideloadly\sideloadly.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if ($sideloadly) {
    Start-Process $sideloadly
    Write-Host "Sideloadly is open: drag in $dest and press Start. Your data is kept when you install over the top."
} else {
    Write-Host "Open Sideloadly and drag in $dest."
}

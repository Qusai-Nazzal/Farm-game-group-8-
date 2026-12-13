<#
.SYNOPSIS
  Runs the two-process multiplayer driver (host + client) headless and
  reports combined results. Cleans user://mp_test markers first.
#>
[CmdletBinding()]
param(
    [int]$TimeoutSeconds = 420,
    [string]$Scene = 'res://tests/mp_driver.tscn',
    [switch]$KeepMarkers,
    [string]$LoadPath = ''
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$godot = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
# user:// for "Farm Game" (project name in project.godot).
$markerDirName = "Farm Game\mp_test"
$candidates = @(
    (Join-Path $env:APPDATA "Godot\app_userdata\$markerDirName"),
    (Join-Path $env:LOCALAPPDATA "Godot\app_userdata\$markerDirName")
)
$markerDir = $null
foreach ($c in $candidates) {
    $codex = Join-Path (Split-Path -Parent $c) "Farm Game"
    if (Test-Path $codex) { $markerDir = $c; break }
}
if (-not $markerDir) { $markerDir = Join-Path $env:APPDATA "Godot\app_userdata\$markerDirName" }
if (-not $KeepMarkers -and (Test-Path $markerDir)) { Remove-Item $markerDir -Recurse -Force }
New-Item -ItemType Directory -Path $markerDir -Force | Out-Null
Write-Host "marker dir: $markerDir"

function Start-Role([string]$Role) {
    $log = Join-Path $root "mp_$Role.log"
    if (Test-Path $log) { Remove-Item $log -Force }
    $argList = @('--headless', '--path', $root, $Scene, '--', "--role=$Role")
    if ($LoadPath) { $argList += "--load=$LoadPath" }
    $p = Start-Process -FilePath $godot `
        -ArgumentList $argList `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
    Write-Host "started $Role pid=$($p.Id)"
    return $p
}

$hostProc = Start-Role 'host'
Start-Sleep -Seconds 2
$clientProc = Start-Role 'client'

$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $hostProc.Refresh(); $clientProc.Refresh()
    if ($hostProc.HasExited -and $clientProc.HasExited) { break }
    Start-Sleep -Seconds 5
}
foreach ($pair in @(@('host', $hostProc), @('client', $clientProc))) {
    $name = $pair[0]; $proc = $pair[1]
    $proc.Refresh()
    if (-not $proc.HasExited) {
        Write-Host "$name still running after timeout - killing"
        Stop-Process -Id $proc.Id -Force
    }
}
Start-Sleep -Seconds 3

$overallFail = 0
foreach ($role in @('host', 'client')) {
    $log = Join-Path $root "mp_$role.log"
    Write-Host "`n=== $role log (MPCHECK/MPRESULT) ==="
    if (Test-Path $log) {
        Get-Content $log | Select-String -Pattern 'MPCHECK|MPRESULT' | ForEach-Object { Write-Host $_.Line.Trim() }
    }
    $res = Join-Path $markerDir "result_$role.txt"
    if (Test-Path $res) {
        Write-Host "--- result_$role ---"
        Get-Content $res | ForEach-Object { Write-Host $_ }
        if ((Get-Content $res -Raw) -match 'failures=([1-9])') { $overallFail = 1 }
    } else {
        Write-Host "--- result_$role MISSING ---"
        $overallFail = 1
    }
    $err = "$log.err"
    if ((Test-Path $err) -and (Get-Item $err).Length -gt 0) {
        Write-Host "--- $role stderr (first 15 lines) ---"
        Get-Content $err -TotalCount 15 | ForEach-Object { Write-Host $_ }
    }
}
Write-Host "`nOVERALL: $(if ($overallFail -eq 0) { 'PASS' } else { 'FAIL' })"
exit $overallFail

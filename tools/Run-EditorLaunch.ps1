<#
.SYNOPSIS
  Launch headless editor once, wait for startup import scan to finish,
  then stop it. Prints the (Re)Importing step count from the editor log.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Label,
    [int]$TimeoutSeconds = 360
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$godot = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
$root  = Split-Path -Parent $PSScriptRoot
$log   = Join-Path $root "$Label.log"
if (Test-Path $log) { Remove-Item $log -Force }
if (Test-Path "$log.err") { Remove-Item "$log.err" -Force }

$p = Start-Process -FilePath $godot `
    -ArgumentList '--headless', '--editor', '--path', $root `
    -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru
Write-Host "[$Label] editor pid=$($p.Id) started $(Get-Date -Format 'HH:mm:ss')"

$ready = $false
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 10
    if ($p.HasExited) { break }
    if (Test-Path $log) {
        $m = Select-String -LiteralPath $log -Pattern 'Editor layout ready' -SimpleMatch -ErrorAction SilentlyContinue
        if ($m) { $ready = $true; break }
    }
}
Start-Sleep -Seconds 10
if (-not $p.HasExited) {
    Stop-Process -Id $p.Id -Force
    Write-Host "[$Label] editor stopped (ready=$ready)"
} else {
    Write-Host "[$Label] editor already exited (ready=$ready)"
}
Start-Sleep -Seconds 3

$steps = $null
if (Test-Path $log) {
    $hit = Select-String -LiteralPath $log -Pattern 'Started \(Re\)Importing Assets \((\d+) steps\)' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit -and $hit.Line -match '\((\d+) steps\)') { $steps = $Matches[1] }
}
if ($null -eq $steps) { $steps = '0 (no reimport started)' }
Write-Host "[$Label] REIMPORT_STEPS=$steps"

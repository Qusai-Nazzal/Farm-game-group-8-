<#
.SYNOPSIS
  Snapshot .godot/imported cache + vendor .import sidecars and compare snapshots.

.DESCRIPTION
  Helper is named Compare-CacheSnapshots (NOT "Diff" -- "Diff" conflicts with
  PowerShell's built-in "Diff" alias for Compare-Object).

  Usage:
    .\tools\Compare-CacheSnapshots.ps1 -Mode Snapshot -OutFile snap0.json
    .\tools\Compare-CacheSnapshots.ps1 -Mode Compare  -Baseline snap0.json -Current snap1.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Mode,
    [string]$OutFile,
    [string]$Baseline,
    [string]$Current,
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-CacheSnapshot {
    param([string]$Root)
    $importedDir = Join-Path $Root '.godot\imported'
    $vendorDir   = Join-Path $Root 'vendor\thetogi'
    $rows = New-Object System.Collections.Generic.List[object]

    foreach ($f in (Get-ChildItem -LiteralPath $importedDir -File)) {
        $rows.Add([ordered]@{
            RelPath  = ".godot/imported/$($f.Name)"
            Length   = $f.Length
            MtimeUtc = $f.LastWriteTimeUtc.ToString('o')
            Sha256   = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        }) | Out-Null
    }
    foreach ($f in (Get-ChildItem -LiteralPath $vendorDir -Recurse -File -Filter '*.import')) {
        $rel = $f.FullName.Substring($Root.Length).TrimStart('\') -replace '\\', '/'
        $rows.Add([ordered]@{
            RelPath  = $rel
            Length   = $f.Length
            MtimeUtc = $f.LastWriteTimeUtc.ToString('o')
            Sha256   = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        }) | Out-Null
    }
    return ,$rows.ToArray()
}

function Compare-CacheSnapshots {
    param(
        [Parameter(Mandatory = $true)]$BaselineRows,
        [Parameter(Mandatory = $true)]$CurrentRows
    )
    $base = @{}
    foreach ($r in $BaselineRows) { $base[$r.RelPath] = $r }
    $curr = @{}
    foreach ($r in $CurrentRows) { $curr[$r.RelPath] = $r }

    $added = @(); $removed = @(); $modified = @(); $unchanged = 0
    foreach ($k in $curr.Keys) {
        if (-not $base.ContainsKey($k)) { $added += $k }
        elseif ($base[$k].Sha256 -ne $curr[$k].Sha256 -or $base[$k].MtimeUtc -ne $curr[$k].MtimeUtc) { $modified += $k }
        else { $unchanged++ }
    }
    foreach ($k in $base.Keys) {
        if (-not $curr.ContainsKey($k)) { $removed += $k }
    }
    [pscustomobject]@{
        Added    = @($added | Sort-Object)
        Removed  = @($removed | Sort-Object)
        Modified = @($modified | Sort-Object)
        Unchanged = $unchanged
    }
}

switch ($Mode) {
    'Snapshot' {
        if (-not $OutFile) { throw '-OutFile is required for Snapshot mode' }
        $snap = Get-CacheSnapshot -Root $ProjectRoot
        ConvertTo-Json -InputObject @($snap) -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
        Write-Host "Snapshot written: $OutFile ($($snap.Count) files)"
    }
    'Compare' {
        if (-not $Baseline -or -not $Current) { throw '-Baseline and -Current are required for Compare mode' }
        $b = @(Get-Content -LiteralPath $Baseline -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop)
        $c = @(Get-Content -LiteralPath $Current -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop)
        # Unwrap single-element JSON arrays that PS 5.1 may hand back flattened.
        if ($b.Count -eq 1 -and $b[0] -is [System.Array]) { $b = @($b[0]) }
        if ($c.Count -eq 1 -and $c[0] -is [System.Array]) { $c = @($c[0]) }
        $result = Compare-CacheSnapshots -BaselineRows $b -CurrentRows $c
        Write-Host "Added:    $($result.Added.Count)"
        Write-Host "Removed:  $($result.Removed.Count)"
        Write-Host "Modified: $($result.Modified.Count)"
        Write-Host "Unchanged:$($result.Unchanged)"
        if ($result.Added.Count)    { Write-Host "`n--- Added (first 20) ---";    $result.Added    | Select-Object -First 20 | ForEach-Object { Write-Host $_ } }
        if ($result.Removed.Count)  { Write-Host "`n--- Removed (first 20) ---";  $result.Removed  | Select-Object -First 20 | ForEach-Object { Write-Host $_ } }
        if ($result.Modified.Count) { Write-Host "`n--- Modified (first 20) ---"; $result.Modified | Select-Object -First 20 | ForEach-Object { Write-Host $_ } }
    }
    default { throw "Unknown Mode '$Mode' (use Snapshot or Compare)" }
}

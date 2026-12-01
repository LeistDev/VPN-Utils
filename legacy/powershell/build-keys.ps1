#requires -Version 5.1
<#
.SYNOPSIS
    Regenerate src\Keys.ps1 from a copy of hpwnr's src/keys.rs.

.DESCRIPTION
    The key material is public (it is embedded in the Happ / v2RayTun clients
    and republished by the hpwnr project). This script only re-serialises the
    Rust tables into PowerShell so the data file can be reproduced.

.EXAMPLE
    .\tools\build-keys.ps1 -KeysRs C:\path\to\hpwnr\src\keys.rs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$KeysRs,
    [string]$OutFile = (Join-Path $PSScriptRoot 'src\Keys.ps1')
)

$ErrorActionPreference = 'Stop'
$src = Get-Content -LiteralPath $KeysRs -Raw

function ConvertFrom-RustString([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $s.Length; $i++) {
        $c = $s[$i]
        if ($c -eq [char]'\' -and $i + 1 -lt $s.Length) {
            switch ($s[$i + 1]) {
                'n' { [void]$sb.Append("`n"); $i++ }
                'r' { [void]$sb.Append("`r"); $i++ }
                't' { [void]$sb.Append("`t"); $i++ }
                '0' { [void]$sb.Append([char]0); $i++ }
                '"' { [void]$sb.Append('"'); $i++ }
                "'" { [void]$sb.Append("'"); $i++ }
                '\' { [void]$sb.Append('\'); $i++ }
                default { [void]$sb.Append($c) }
            }
        }
        else { [void]$sb.Append($c) }
    }
    return $sb.ToString()
}

function Quote-Ps([string]$s) { "'" + ($s -replace "'", "''") + "'" }

$pkcs1Block = [regex]::Match($src, '(?s)PKCS1_KEYS:\s*\[&str;\s*4\]\s*=\s*\[(.*?)\];').Groups[1].Value
$pkcs1 = [regex]::Matches($pkcs1Block, '"([A-Za-z0-9+/=]+)"') | ForEach-Object { $_.Groups[1].Value }

$c5Block = [regex]::Match($src, '(?s)CRYPT5_PKCS8:.*?=\s*&\[(.*?)\n\];').Groups[1].Value
$c5 = [regex]::Matches($c5Block, '\("([a-z0-9]{8})",\s*"([A-Za-z0-9+/=]+)"\)')

$v2Block = [regex]::Match($src, '(?s)V2_KEYS:.*?=\s*&\[(.*?)\n\];').Groups[1].Value
$v2 = [regex]::Matches($v2Block, '\("([a-zA-Z0-9]+)",\s*"([A-Za-z0-9+/=]+)"\)')

$aesBlock = [regex]::Match($src, '(?s)AES_GCM_KEYS:.*?=\s*&\[(.*?)\n\];').Groups[1].Value
$aes = [regex]::Matches($aesBlock, '\("(key\d{2})",\s*\*b"((?:[^"\\]|\\.)*)"\)')

if ($pkcs1.Count -ne 4 -or $c5.Count -eq 0 -or $v2.Count -eq 0 -or $aes.Count -eq 0) {
    throw "Unexpected keys.rs layout: pkcs1=$($pkcs1.Count) crypt5=$($c5.Count) v2=$($v2.Count) aes=$($aes.Count)"
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('# Auto-generated from the public hpwnr key table (src/keys.rs).')
[void]$sb.AppendLine('# RSA private keys embedded in the Happ / v2RayTun clients.')
[void]$sb.AppendLine('# Do not edit by hand; regenerate with tools/build-keys.ps1.')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('# crypt..crypt4: RSA PKCS#1 DER, base64 (index 0=crypt, 1=crypt2, 2=crypt3, 3=crypt4)')
[void]$sb.AppendLine('$script:PKCS1_KEYS = @(')
[void]$sb.AppendLine(($pkcs1 | ForEach-Object { '    ' + (Quote-Ps $_) }) -join ",`r`n")
[void]$sb.AppendLine(')')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('# crypt5: RSA PKCS#8 DER, base64, keyed by an 8-char marker')
[void]$sb.AppendLine('$script:CRYPT5_KEYS = @{')
[void]$sb.AppendLine((($c5 | ForEach-Object { '    ' + (Quote-Ps $_.Groups[1].Value) + ' = ' + (Quote-Ps $_.Groups[2].Value) }) -join "`r`n"))
[void]$sb.AppendLine('}')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('# v2raytun: RSA PKCS#8 DER, base64')
[void]$sb.AppendLine('$script:V2_KEYS = @{')
[void]$sb.AppendLine((($v2 | ForEach-Object { '    ' + (Quote-Ps $_.Groups[1].Value) + ' = ' + (Quote-Ps $_.Groups[2].Value) }) -join "`r`n"))
[void]$sb.AppendLine('}')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('# AES-128-GCM subscription-body keys, 16 bytes each')
[void]$sb.AppendLine('$script:AES_GCM_KEYS = @{')
[void]$sb.AppendLine((($aes | ForEach-Object { '    ' + (Quote-Ps $_.Groups[1].Value) + ' = ' + (Quote-Ps (ConvertFrom-RustString $_.Groups[2].Value)) }) -join "`r`n"))
[void]$sb.AppendLine('}')

[System.IO.File]::WriteAllText($OutFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Wrote $OutFile" -ForegroundColor Green
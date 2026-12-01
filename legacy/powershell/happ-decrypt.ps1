#requires -Version 5.1
<#
.SYNOPSIS
    Decrypt Happ and v2RayTun subscription deep links.

.DESCRIPTION
    Reads a happ://cryptN/ or v2raytun://crypt/ link and prints the plaintext
    URL it hides. Also resolves the "open in app" wrappers (happ://add/,
    v2raytun://import/, incy://add|import) and links embedded inside an
    https:// URL.

    With -Fetch, the input is treated as a subscription URL: it is requested,
    and if the server returns an Encrypt-Tag header together with a ?key=keyNN
    parameter, the AES-128-GCM body is decrypted.

.PARAMETER Link
    One or more links to decrypt.

.PARAMETER Path
    A text file with one link per line.

.PARAMETER Fetch
    Fetch the link over HTTP and decrypt an AES-GCM subscription body.

.PARAMETER UserAgent
    User-Agent to send when -Fetch is used.
    Aliases: happ, incy, v2 (or v2raytun).

.PARAMETER Hwid
    Value for the X-HWID header when -Fetch is used.

.PARAMETER Detailed
    Print a table with the detected format instead of only the plaintext.

.PARAMETER Json
    Emit results as JSON.

.PARAMETER SelfTest
    Run the built-in crypto and regression tests.

.PARAMETER OutFile
    Write results to a file instead of the console.

.EXAMPLE
    .\happ-decrypt.ps1 'happ://crypt5/...'

.EXAMPLE
    Get-Content links.txt | .\happ-decrypt.ps1 -Detailed

.EXAMPLE
    .\happ-decrypt.ps1 'https://vpn.example/sub/abc?key=key02' -Fetch -Hwid 1234 -UserAgent happ

.EXAMPLE
    .\happ-decrypt.ps1 -SelfTest
#>
[CmdletBinding(DefaultParameterSetName = 'Link')]
param(
    [Parameter(ParameterSetName = 'Link', Position = 0, ValueFromPipeline = $true)]
    [string[]]$Link,

    [Parameter(ParameterSetName = 'File')]
    [string]$Path,

    [Parameter(ParameterSetName = 'SelfTest')]
    [switch]$SelfTest,

    [switch]$Fetch,
    [string]$UserAgent,
    [string]$Hwid,
    [switch]$Detailed,
    [switch]$Json,
    [string]$OutFile
)

$ErrorActionPreference = 'Stop'
$modulePath = Join-Path $PSScriptRoot 'src\HappDecrypt.psm1'
Import-Module $modulePath -Force

function Resolve-UserAgent([string]$Value) {
    switch ($Value.ToLowerInvariant()) {
        'happ'      { return 'Happ/4.10.1' }
        'incy'      { return 'INCY/3.9.9' }
        'v2'        { return 'v2raytun/android' }
        'v2r'       { return 'v2raytun/android' }
        'v2ray'     { return 'v2raytun/android' }
        'v2raytun'  { return 'v2raytun/android' }
        default     { return $Value }
    }
}

function Get-KeyIdFromUrl([string]$Url) {
    if ($Url -notmatch '\?') { return $null }
    $query = $Url.Split('?', 2)[1].Split('#')[0]
    foreach ($pair in $query.Split('&')) {
        $kv = $pair.Split('=', 2)
        if ($kv[0] -eq 'key' -and $kv.Count -eq 2) { return $kv[1] }
    }
    return $null
}

function Invoke-FetchSubscription([string]$Url) {
    $headers = @{}
    if ($UserAgent) { $headers['User-Agent'] = Resolve-UserAgent $UserAgent }
    if ($Hwid)      { $headers['X-HWID'] = $Hwid }

    $resp = Invoke-WebRequest -Uri $Url -Headers $headers -UseBasicParsing -TimeoutSec 30
    $tag = $null
    foreach ($k in $resp.Headers.Keys) {
        if ($k -ieq 'Encrypt-Tag') { $tag = [string]$resp.Headers[$k]; break }
    }

    $body = $resp.Content
    if ($body -is [byte[]]) { $body = [System.Text.Encoding]::UTF8.GetString($body) }

    $keyId = Get-KeyIdFromUrl $Url
    if ($keyId -and $tag) {
        $plain = Unprotect-HappResponseBody -Body $body -KeyId $keyId -Tag $tag
        return [pscustomobject]@{ Input = $Url; ResolvedLink = $Url; Kind = 'http'; Mode = "aes-gcm:$keyId"; Plaintext = $plain }
    }

    # No AEAD layer: the body may itself be a base64 subscription or plain config.
    return [pscustomobject]@{ Input = $Url; ResolvedLink = $Url; Kind = 'http'; Mode = 'plain'; Plaintext = $body }
}

$results = New-Object System.Collections.Generic.List[object]
$runSelfTest = $SelfTest

if ($runSelfTest) {
    $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $vectorFile = Join-Path $repoRoot 'tests\vectors.json'
    $ok = Invoke-HappSelfTest -VectorFile $vectorFile
    exit ([int](-not $ok))
}

$inputs = New-Object System.Collections.Generic.List[string]
if ($PSCmdlet.ParameterSetName -eq 'File') {
    foreach ($line in (Get-Content -LiteralPath $Path)) {
        $line = $line.Trim()
        if ($line -and -not $line.StartsWith('#')) { $inputs.Add($line) }
    }
}
elseif ($Link) {
    foreach ($l in $Link) { $inputs.Add($l) }
}
else {
    if ([Console]::IsInputRedirected) {
        $stdin = [Console]::In.ReadToEnd()
        foreach ($line in ($stdin -split "`r?`n")) {
            $line = $line.Trim()
            if ($line -and -not $line.StartsWith('#')) { $inputs.Add($line) }
        }
    }
}

if ($inputs.Count -eq 0) {
    Write-Error 'No link supplied. Pass a link, -Path, or pipe links on stdin.'
    exit 1
}

foreach ($item in $inputs) {
    try {
        if ($Fetch) {
            $results.Add((Invoke-FetchSubscription $item))
        }
        else {
            $results.Add((Unprotect-HappLink -Link $item -Detailed))
        }
    }
    catch {
        $results.Add([pscustomobject]@{
            Input = $item; ResolvedLink = $null; Kind = 'error'; Mode = $null
            Plaintext = $null; Error = $_.Exception.Message
        })
    }
}

$hadError = @($results | Where-Object { $_.PSObject.Properties['Error'] -and $_.Error }).Count -gt 0

$text = if ($Json) {
    if ($results.Count -eq 1) { $results[0] | ConvertTo-Json -Depth 4 }
    else { ,$results | ConvertTo-Json -Depth 4 }
}
elseif ($Detailed) {
    $lines = foreach ($r in $results) {
        if ($r.PSObject.Properties['Error'] -and $r.Error) {
            "ERROR  $($r.Input)`n       $($r.Error)"
        }
        else {
            $short = if ($r.Input.Length -gt 60) { $r.Input.Substring(0, 57) + '...' } else { $r.Input }
            "$($r.Mode)  $short`n  -> $($r.Plaintext)"
        }
    }
    $lines -join "`n`n"
}
else {
    ($results | ForEach-Object { if ($_.Plaintext) { $_.Plaintext } else { "ERROR: $($_.Error)" } }) -join "`n"
}

if ($OutFile) {
    Set-Content -LiteralPath $OutFile -Value $text -Encoding UTF8
}
else {
    Write-Output $text
}

exit ([int]$hadError)
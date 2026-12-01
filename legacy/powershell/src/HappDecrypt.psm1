#requires -Version 5.1
<#
    HappDecrypt — decrypt Happ / v2RayTun subscription deep links.

    Implements the five `happ://crypt*` generations and `v2raytun://crypt/`:

        crypt / crypt2 / crypt3 / crypt4  RSA PKCS#1 v1.5 over fixed blocks
        crypt5                             RSA-4096 + ChaCha20-Poly1305 (salted & legacy layouts)
        v2raytun://crypt/                  RSA PKCS#1 v1.5, one block

    plus the AES-128-GCM layer that Happ servers put on subscription bodies
    (`?key=keyNN` + the `encrypt-tag` response header).

    No external binaries or modules are required: everything runs on
    .NET Framework cryptography plus the ChaCha20 / Poly1305 / GHASH
    implementations in this file.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Numerics | Out-Null

. (Join-Path $PSScriptRoot 'Keys.ps1')

# ---------------------------------------------------------------------------
# Base64
# ---------------------------------------------------------------------------

# Decode base64 tolerantly: ignores whitespace, accepts the URL-safe alphabet
# and restores missing padding. Mirrors b64DecodeFlexible() in the clients.
function ConvertFrom-Base64Flexible {
    param([Parameter(Mandatory)][string]$Text)

    $sb = New-Object System.Text.StringBuilder ($Text.Length + 4)
    foreach ($ch in $Text.ToCharArray()) {
        switch ($ch) {
            { $_ -eq ' ' -or $_ -eq "`n" -or $_ -eq "`r" -or $_ -eq "`t" } { continue }
            '-' { [void]$sb.Append('+'); continue }
            '_' { [void]$sb.Append('/'); continue }
            default { [void]$sb.Append($ch) }
        }
    }
    $clean = $sb.ToString()
    switch ($clean.Length % 4) {
        2 { $clean += '==' }
        3 { $clean += '=' }
    }
    return , [System.Convert]::FromBase64String($clean)
}

function ConvertTo-Base64String {
    param([Parameter(Mandatory)][byte[]]$Bytes)
    return [System.Convert]::ToBase64String($Bytes)
}

# ---------------------------------------------------------------------------
# Byte helpers
# ---------------------------------------------------------------------------

function Get-AsciiBytes {
    param([Parameter(Mandatory)][string]$Text)
    return , [System.Text.Encoding]::ASCII.GetBytes($Text)
}

function Get-Utf8Bytes {
    param([Parameter(Mandatory)][string]$Text)
    return , [System.Text.Encoding]::UTF8.GetBytes($Text)
}

# Swap every adjacent byte pair (ABCD -> BADC). Self-inverse.
function Switch-BytePairs {
    param([Parameter(Mandatory)][byte[]]$Bytes)

    $r = [byte[]]$Bytes.Clone()
    for ($i = 0; $i + 1 -lt $r.Length; $i += 2) {
        $t = $r[$i]; $r[$i] = $r[$i + 1]; $r[$i + 1] = $t
    }
    return , $r
}

# Swap the two 2-byte halves of every 4-byte block (ABCD -> CDAB). Self-inverse.
function Switch-BlockPairs {
    param([Parameter(Mandatory)][byte[]]$Bytes)

    $r = [byte[]]$Bytes.Clone()
    $full = $r.Length - ($r.Length % 4)
    for ($i = 0; $i -lt $full; $i += 4) {
        $t = $r[$i];     $r[$i]     = $r[$i + 2]; $r[$i + 2] = $t
        $t = $r[$i + 1]; $r[$i + 1] = $r[$i + 3]; $r[$i + 3] = $t
    }
    return , $r
}

function Get-ByteRange {
    param(
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter(Mandatory)][int]$Offset,
        [Parameter(Mandatory)][int]$Length
    )
    $out = New-Object byte[] $Length
    [Array]::Copy($Bytes, $Offset, $out, 0, $Length)
    return , $out
}

function Join-ByteArrays {
    param([byte[][]]$Parts)

    $len = 0
    foreach ($p in $Parts) { $len += $p.Length }
    $out = New-Object byte[] $len
    $off = 0
    foreach ($p in $Parts) {
        [Array]::Copy($p, 0, $out, $off, $p.Length)
        $off += $p.Length
    }
    return , $out
}

# ---------------------------------------------------------------------------
# DER / RSA key parsing
# ---------------------------------------------------------------------------

function Read-DerElement {
    param(
        [Parameter(Mandatory)][byte[]]$Data,
        [Parameter(Mandatory)][ref]$Offset
    )

    $o = $Offset.Value
    if ($o + 2 -gt $Data.Length) { throw 'DER: truncated element' }
    $tag = [int]$Data[$o]; $o++
    $len = [int]$Data[$o]; $o++
    if (($len -band 0x80) -ne 0) {
        $n = $len -band 0x7F
        if ($n -eq 0 -or $n -gt 4) { throw 'DER: unsupported length form' }
        $len = 0
        for ($i = 0; $i -lt $n; $i++) { $len = ($len -shl 8) -bor [int]$Data[$o]; $o++ }
    }
    if ($o + $len -gt $Data.Length) { throw 'DER: value exceeds buffer' }
    $value = New-Object byte[] $len
    [Array]::Copy($Data, $o, $value, 0, $len)
    $Offset.Value = $o + $len
    return [pscustomobject]@{ Tag = $tag; Value = $value }
}

# DER INTEGER -> unsigned big-endian magnitude (strip the sign pad byte).
function ConvertFrom-DerInteger {
    param([Parameter(Mandatory)][byte[]]$Value)

    $i = 0
    while ($i -lt $Value.Length - 1 -and $Value[$i] -eq 0) { $i++ }
    $len = $Value.Length - $i
    $out = New-Object byte[] $len
    [Array]::Copy($Value, $i, $out, 0, $len)
    return , $out
}

function Read-DerSequenceItems {
    param([Parameter(Mandatory)][byte[]]$Der)

    $off = 0
    $seq = Read-DerElement -Data $Der -Offset ([ref]$off)
    $inner = $seq.Value
    $p = 0
    $items = New-Object System.Collections.Generic.List[object]
    while ($p -lt $inner.Length) {
        $items.Add((Read-DerElement -Data $inner -Offset ([ref]$p)))
    }
    return , $items.ToArray()
}

# PKCS#1 RSAPrivateKey -> RSAParameters
function ConvertFrom-Pkcs1PrivateKey {
    param([Parameter(Mandatory)][byte[]]$Der)

    $items = Read-DerSequenceItems -Der $Der
    if ($items.Count -lt 9) { throw 'PKCS#1: expected 9 integers' }

    $rp = New-Object System.Security.Cryptography.RSAParameters
    $rp.Modulus  = ConvertFrom-DerInteger $items[1].Value
    $rp.Exponent = ConvertFrom-DerInteger $items[2].Value
    $rp.D        = ConvertFrom-DerInteger $items[3].Value
    $rp.P        = ConvertFrom-DerInteger $items[4].Value
    $rp.Q        = ConvertFrom-DerInteger $items[5].Value
    $rp.DP       = ConvertFrom-DerInteger $items[6].Value
    $rp.DQ       = ConvertFrom-DerInteger $items[7].Value
    $rp.InverseQ = ConvertFrom-DerInteger $items[8].Value
    return $rp
}

# PKCS#8 PrivateKeyInfo -> RSAParameters
function ConvertFrom-Pkcs8PrivateKey {
    param([Parameter(Mandatory)][byte[]]$Der)

    $items = Read-DerSequenceItems -Der $Der
    if ($items.Count -lt 3 -or $items[2].Tag -ne 0x04) {
        throw 'PKCS#8: privateKey OCTET STRING not found'
    }
    return (ConvertFrom-Pkcs1PrivateKey -Der $items[2].Value)
}

function New-RsaFromBase64 {
    param(
        [Parameter(Mandatory)][string]$Base64,
        [switch]$Pkcs8
    )

    $der = ConvertFrom-Base64Flexible $Base64
    $params = if ($Pkcs8) { ConvertFrom-Pkcs8PrivateKey $der } else { ConvertFrom-Pkcs1PrivateKey $der }

    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    $rsa.PersistKeyInCsp = $false
    $rsa.ImportParameters($params)
    return $rsa
}

function Invoke-RsaDecryptPkcs1 {
    param(
        [Parameter(Mandatory)][System.Security.Cryptography.RSA]$Key,
        [Parameter(Mandatory)][byte[]]$Ciphertext
    )

    # RSACryptoServiceProvider.Decrypt(..., $false) is PKCS#1 v1.5.
    return , $Key.Decrypt($Ciphertext, $false)
}

# ---------------------------------------------------------------------------
# ChaCha20 / Poly1305 (RFC 8439)
# ---------------------------------------------------------------------------

function Get-LittleEndianUInt32 {
    param([byte[]]$Bytes, [int]$Offset)
    return ([uint64]$Bytes[$Offset]) -bor
           (([uint64]$Bytes[$Offset + 1]) -shl 8) -bor
           (([uint64]$Bytes[$Offset + 2]) -shl 16) -bor
           (([uint64]$Bytes[$Offset + 3]) -shl 24)
}

# One ChaCha20 64-byte keystream block for the given counter.
function Get-Chacha20Block {
    param(
        [Parameter(Mandatory)][uint64[]]$BaseState,
        [Parameter(Mandatory)][uint32]$Counter
    )

    $x = New-Object uint64[] 16
    [Array]::Copy($BaseState, $x, 16)
    $x[12] = [uint64]$Counter

    $mask = [uint64]4294967295

    for ($dbl = 0; $dbl -lt 10; $dbl++) {
        # column rounds
        foreach ($q in @(@(0, 4, 8, 12), @(1, 5, 9, 13), @(2, 6, 10, 14), @(3, 7, 11, 15),
                         @(0, 5, 10, 15), @(1, 6, 11, 12), @(2, 7, 8, 13), @(3, 4, 9, 14))) {
            $a = $q[0]; $b = $q[1]; $c = $q[2]; $d = $q[3]

            $x[$a] = (($x[$a] + $x[$b]) -band $mask)
            $r = $x[$d] -bxor $x[$a]
            $x[$d] = (((($r -shl 16) -bor ($r -shr 16))) -band $mask)

            $x[$c] = (($x[$c] + $x[$d]) -band $mask)
            $r = $x[$b] -bxor $x[$c]
            $x[$b] = (((($r -shl 12) -bor ($r -shr 20))) -band $mask)

            $x[$a] = (($x[$a] + $x[$b]) -band $mask)
            $r = $x[$d] -bxor $x[$a]
            $x[$d] = (((($r -shl 8) -bor ($r -shr 24))) -band $mask)

            $x[$c] = (($x[$c] + $x[$d]) -band $mask)
            $r = $x[$b] -bxor $x[$c]
            $x[$b] = (((($r -shl 7) -bor ($r -shr 25))) -band $mask)
        }
    }

    $out = New-Object byte[] 64
    for ($i = 0; $i -lt 16; $i++) {
        # Word 12 of the input is the block counter; the working state holds a
        # copy of it, so the final "+ original state" step must add the counter.
        $orig = if ($i -eq 12) { $Counter } else { $BaseState[$i] }
        $w = ($x[$i] + $orig) -band $mask
        $out[4 * $i]     = [byte]($w -band 0xFF)
        $out[4 * $i + 1] = [byte](($w -shr 8) -band 0xFF)
        $out[4 * $i + 2] = [byte](($w -shr 16) -band 0xFF)
        $out[4 * $i + 3] = [byte](($w -shr 24) -band 0xFF)
    }
    return , $out
}

function Get-Chacha20BaseState {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Nonce
    )

    if ($Key.Length -ne 32) { throw "ChaCha20: key must be 32 bytes, got $($Key.Length)" }
    if ($Nonce.Length -ne 12) { throw "ChaCha20: nonce must be 12 bytes, got $($Nonce.Length)" }

    $sigma = [System.Text.Encoding]::ASCII.GetBytes('expand 32-byte k')
    $st = New-Object uint64[] 16
    $st[0] = Get-LittleEndianUInt32 $sigma 0
    $st[1] = Get-LittleEndianUInt32 $sigma 4
    $st[2] = Get-LittleEndianUInt32 $sigma 8
    $st[3] = Get-LittleEndianUInt32 $sigma 12
    for ($i = 0; $i -lt 8; $i++) { $st[4 + $i] = Get-LittleEndianUInt32 $Key (4 * $i) }
    $st[13] = Get-LittleEndianUInt32 $Nonce 0
    $st[14] = Get-LittleEndianUInt32 $Nonce 4
    $st[15] = Get-LittleEndianUInt32 $Nonce 8
    return , $st
}

function Invoke-Chacha20Xor {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Nonce,
        [uint32]$Counter = 0,
        [Parameter(Mandatory)][byte[]]$Data
    )

    $state = Get-Chacha20BaseState -Key $Key -Nonce $Nonce
    $out = New-Object byte[] $Data.Length
    $pos = 0
    while ($pos -lt $Data.Length) {
        $ks = Get-Chacha20Block -BaseState $state -Counter ([uint32]$Counter)
        $n = [Math]::Min(64, $Data.Length - $pos)
        for ($i = 0; $i -lt $n; $i++) { $out[$pos + $i] = [byte]($Data[$pos + $i] -bxor $ks[$i]) }
        $pos += $n
        if ($Counter -eq [uint32]::MaxValue) { $Counter = [uint32]0 } else { $Counter = [uint32]($Counter + 1) }
    }
    return , $out
}

# Little-endian byte[] -> non-negative BigInteger
function ConvertTo-BigIntegerLE {
    param([Parameter(Mandatory)][byte[]]$Bytes)

    $tmp = New-Object byte[] ($Bytes.Length + 1)
    [Array]::Copy($Bytes, 0, $tmp, 0, $Bytes.Length)
    $tmp[$Bytes.Length] = 0
    return [System.Numerics.BigInteger]::new([byte[]]$tmp)
}

function ConvertFrom-BigIntegerLE {
    param(
        [Parameter(Mandatory)][System.Numerics.BigInteger]$Value,
        [Parameter(Mandatory)][int]$Length
    )

    $b = $Value.ToByteArray()
    $out = New-Object byte[] $Length
    $n = [Math]::Min($Length, $b.Length)
    [Array]::Copy($b, 0, $out, 0, $n)
    return , $out
}

function ConvertFrom-BigIntegerBE {
    param(
        [Parameter(Mandatory)][System.Numerics.BigInteger]$Value,
        [Parameter(Mandatory)][int]$Length
    )

    $le = ConvertFrom-BigIntegerLE -Value $Value -Length $Length
    $out = New-Object byte[] $Length
    for ($i = 0; $i -lt $Length; $i++) { $out[$i] = $le[$Length - 1 - $i] }
    return , $out
}

# Poly1305 one-time authenticator
function Get-Poly1305Tag {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Message
    )

    if ($Key.Length -ne 32) { throw "Poly1305: key must be 32 bytes, got $($Key.Length)" }

    $maskBytes = [byte[]](0xFF, 0xFF, 0xFF, 0x0F, 0xFC, 0xFF, 0xFF, 0x0F,
                          0xFC, 0xFF, 0xFF, 0x0F, 0xFC, 0xFF, 0xFF, 0x0F)
    $rBytes = New-Object byte[] 16
    [Array]::Copy($Key, 0, $rBytes, 0, 16)
    for ($i = 0; $i -lt 16; $i++) { $rBytes[$i] = [byte]($rBytes[$i] -band $maskBytes[$i]) }

    $r = ConvertTo-BigIntegerLE $rBytes
    $s = ConvertTo-BigIntegerLE (Get-ByteRange -Bytes $Key -Offset 16 -Length 16)

    $p = ([System.Numerics.BigInteger]::One -shl 130) - 5
    $two128 = [System.Numerics.BigInteger]::One -shl 128
    $acc = [System.Numerics.BigInteger]::Zero

    $off = 0
    while ($off -lt $Message.Length) {
        $n = [Math]::Min(16, $Message.Length - $off)
        $chunk = Get-ByteRange -Bytes $Message -Offset $off -Length $n
        $withOne = New-Object byte[] ($n + 1)
        [Array]::Copy($chunk, 0, $withOne, 0, $n)
        $withOne[$n] = 1
        $acc = (($acc + (ConvertTo-BigIntegerLE $withOne)) * $r) % $p
        $off += $n
    }

    $tag = ($acc + $s) % $two128
    return , (ConvertFrom-BigIntegerLE -Value $tag -Length 16)
}

# ChaCha20-Poly1305 AEAD open. Input is ciphertext || 16-byte tag.
function Invoke-Chacha20Poly1305Decrypt {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Nonce,
        [Parameter(Mandatory)][byte[]]$CiphertextWithTag,
        [byte[]]$Aad = @()
    )

    if ($CiphertextWithTag.Length -lt 16) { throw 'ChaCha20-Poly1305: ciphertext shorter than tag' }
    $ct = Get-ByteRange -Bytes $CiphertextWithTag -Offset 0 -Length ($CiphertextWithTag.Length - 16)
    $tag = Get-ByteRange -Bytes $CiphertextWithTag -Offset ($CiphertextWithTag.Length - 16) -Length 16

    # Poly1305 key = first 32 bytes of the ChaCha20 block at counter 0.
    $polyKey = Get-Chacha20Block -BaseState (Get-Chacha20BaseState -Key $Key -Nonce $Nonce) -Counter 0
    $polyKey = Get-ByteRange -Bytes $polyKey -Offset 0 -Length 32

    # MAC input: aad || pad16(aad) || ct || pad16(ct) || le64(len(aad)) || le64(len(ct))
    # (RFC 8439 uses little-endian lengths.)
    $aadPad = (16 - ($Aad.Length % 16)) % 16
    $ctPad = (16 - ($ct.Length % 16)) % 16
    $lenBlock = New-Object byte[] 16
    $abits = [uint64]$Aad.Length
    $cbits = [uint64]$ct.Length
    for ($i = 0; $i -lt 8; $i++) {
        $lenBlock[$i]     = [byte](($abits -shr (8 * $i)) -band 0xFF)
        $lenBlock[8 + $i] = [byte](($cbits -shr (8 * $i)) -band 0xFF)
    }
    $macInput = Join-ByteArrays @($Aad, (New-Object byte[] $aadPad), $ct, (New-Object byte[] $ctPad), $lenBlock)

    $expected = Get-Poly1305Tag -Key $polyKey -Message $macInput
    $diff = 0
    for ($i = 0; $i -lt 16; $i++) { $diff = $diff -bor ($expected[$i] -bxor $tag[$i]) }
    if ($diff -ne 0) { throw 'ChaCha20-Poly1305: authentication tag mismatch' }

    # Payload keystream starts at counter 1.
    return , (Invoke-Chacha20Xor -Key $Key -Nonce $Nonce -Counter 1 -Data $ct)
}

function ConvertFrom-HexString {
    param([Parameter(Mandatory)][string]$Hex)

    $h = $Hex -replace '\s', ''
    if ($h.Length % 2 -ne 0) { throw 'hex string has an odd length' }
    $out = New-Object byte[] ($h.Length / 2)
    for ($i = 0; $i -lt $out.Length; $i++) {
        $out[$i] = [System.Convert]::ToByte($h.Substring(2 * $i, 2), 16)
    }
    return , $out
}

# ---------------------------------------------------------------------------
# AES-128-GCM (subscription bodies)
# ---------------------------------------------------------------------------

function Invoke-AesEcbRaw {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Data
    )

    $aes = [System.Security.Cryptography.Aes]::Create()
    try {
        $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = $Key
        $enc = $aes.CreateEncryptor()
        try { return , $enc.TransformFinalBlock($Data, 0, $Data.Length) }
        finally { $enc.Dispose() }
    }
    finally { $aes.Dispose() }
}

function ConvertTo-BigIntegerBE {
    param([Parameter(Mandatory)][byte[]]$Bytes)

    $rev = New-Object byte[] $Bytes.Length
    for ($i = 0; $i -lt $Bytes.Length; $i++) { $rev[$i] = $Bytes[$Bytes.Length - 1 - $i] }
    return (ConvertTo-BigIntegerLE $rev)
}

$script:GfR = [System.Numerics.BigInteger]0xE1 -shl 120
$script:GfReduceTable = $null

# One multiply-by-x^{-1} step of GHASH's shift register.
function Invoke-GfShiftDown {
    param([Parameter(Mandatory)][System.Numerics.BigInteger]$Value)
    if (($Value -band 1) -ne 0) { return (($Value -shr 1) -bxor $script:GfR) }
    return ($Value -shr 1)
}

# Contributions of the eight bits shifted out by a byte-wise right shift.
function Get-GfReduceTable {
    if ($null -ne $script:GfReduceTable) { return , $script:GfReduceTable }

    $pow = New-Object System.Numerics.BigInteger[] 8
    $pow[0] = $script:GfR
    for ($k = 1; $k -lt 8; $k++) { $pow[$k] = Invoke-GfShiftDown $pow[$k - 1] }

    $table = New-Object System.Numerics.BigInteger[] 256
    for ($v = 0; $v -lt 256; $v++) {
        $acc = [System.Numerics.BigInteger]::Zero
        for ($j = 0; $j -lt 8; $j++) {
            if ((($v -shr $j) -band 1) -ne 0) { $acc = $acc -bxor $pow[7 - $j] }
        }
        $table[$v] = $acc
    }
    $script:GfReduceTable = $table
    return , $table
}

# Table of single-byte GHASH products: T[b] = b * H, MSB first.
function Get-GfByteTable {
    param([Parameter(Mandatory)][System.Numerics.BigInteger]$H)

    $table = New-Object System.Numerics.BigInteger[] 256
    for ($b = 0; $b -lt 256; $b++) {
        $acc = [System.Numerics.BigInteger]::Zero
        $v = $H
        for ($j = 0; $j -lt 8; $j++) {
            if ((($b -shr (7 - $j)) -band 1) -ne 0) { $acc = $acc -bxor $v }
            $v = Invoke-GfShiftDown $v
        }
        $table[$b] = $acc
    }
    return , $table
}

# Multiply a 128-bit value by H using the byte tables.
function Invoke-GHashMultiply {
    param(
        [Parameter(Mandatory)][System.Numerics.BigInteger]$Value,
        [Parameter(Mandatory)][System.Numerics.BigInteger[]]$ByteTable,
        [Parameter(Mandatory)][System.Numerics.BigInteger[]]$ReduceTable
    )

    $bytes = ConvertFrom-BigIntegerBE -Value $Value -Length 16
    $z = [System.Numerics.BigInteger]::Zero
    # GHASH consumes the least significant byte first in this shift-down form.
    for ($bi = 15; $bi -ge 0; $bi--) {
        $z = (($z -shr 8) -bxor $ReduceTable[[int]($z -band 0xFF)]) -bxor $ByteTable[[int]$bytes[$bi]]
    }
    return $z
}

# GHASH over AAD and ciphertext plus the bit-length block.
function Get-GHash {
    param(
        [Parameter(Mandatory)][System.Numerics.BigInteger]$H,
        [byte[]]$Aad = @(),
        [byte[]]$Ciphertext = @()
    )

    $byteTable = Get-GfByteTable -H $H
    $reduceTable = Get-GfReduceTable
    $y = [System.Numerics.BigInteger]::Zero

    foreach ($block in (Get-PaddedBlocks $Aad)) {
        $y = Invoke-GHashMultiply -Value ($y -bxor (ConvertTo-BigIntegerBE $block)) -ByteTable $byteTable -ReduceTable $reduceTable
    }
    foreach ($block in (Get-PaddedBlocks $Ciphertext)) {
        $y = Invoke-GHashMultiply -Value ($y -bxor (ConvertTo-BigIntegerBE $block)) -ByteTable $byteTable -ReduceTable $reduceTable
    }

    $lenBlock = New-Object byte[] 16
    $abits = [uint64]$Aad.Length * 8
    $cbits = [uint64]$Ciphertext.Length * 8
    for ($i = 0; $i -lt 8; $i++) {
        $lenBlock[7 - $i]  = [byte](($abits -shr (8 * $i)) -band 0xFF)
        $lenBlock[15 - $i] = [byte](($cbits -shr (8 * $i)) -band 0xFF)
    }
    $y = Invoke-GHashMultiply -Value ($y -bxor (ConvertTo-BigIntegerBE $lenBlock)) -ByteTable $byteTable -ReduceTable $reduceTable
    return , (ConvertFrom-BigIntegerBE -Value $y -Length 16)
}

function Get-PaddedBlocks {
    param([byte[]]$Bytes)

    $blocks = New-Object System.Collections.Generic.List[byte[]]
    if ($Bytes.Length -eq 0) { return , $blocks.ToArray() }
    $off = 0
    while ($off -lt $Bytes.Length) {
        $n = [Math]::Min(16, $Bytes.Length - $off)
        $b = New-Object byte[] 16
        [Array]::Copy($Bytes, $off, $b, 0, $n)
        $blocks.Add($b)
        $off += $n
    }
    return , $blocks.ToArray()
}

function Invoke-Aes128CtrXor {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$CounterBlock,
        [byte[]]$Data = @()
    )

    $aes = [System.Security.Cryptography.Aes]::Create()
    $enc = $null
    try {
        $aes.Mode = [System.Security.Cryptography.CipherMode]::ECB
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::None
        $aes.Key = $Key
        $enc = $aes.CreateEncryptor()

        $out = New-Object byte[] $Data.Length
        $ctr = [byte[]]$CounterBlock.Clone()
        $ks = New-Object byte[] 16
        $pos = 0
        while ($pos -lt $Data.Length) {
            for ($i = 15; $i -ge 12; $i--) {
                if ($ctr[$i] -eq 0xFF) { $ctr[$i] = 0 } else { $ctr[$i]++; break }
            }
            [void]$enc.TransformBlock($ctr, 0, 16, $ks, 0)
            $n = [Math]::Min(16, $Data.Length - $pos)
            for ($j = 0; $j -lt $n; $j++) { $out[$pos + $j] = [byte]($Data[$pos + $j] -bxor $ks[$j]) }
            $pos += $n
        }
        return , $out
    }
    finally {
        if ($enc) { $enc.Dispose() }
        $aes.Dispose()
    }
}

function Invoke-Aes128GcmDecrypt {
    param(
        [Parameter(Mandatory)][byte[]]$Key,
        [Parameter(Mandatory)][byte[]]$Nonce,
        [byte[]]$Ciphertext = @(),
        [Parameter(Mandatory)][byte[]]$Tag,
        [byte[]]$Aad = @()
    )

    if ($Key.Length -ne 16) { throw "AES-GCM: key must be 16 bytes, got $($Key.Length)" }
    if ($Nonce.Length -ne 12) { throw "AES-GCM: IV must be 12 bytes, got $($Nonce.Length)" }
    if ($Tag.Length -ne 16) { throw "AES-GCM: tag must be 16 bytes, got $($Tag.Length)" }

    $h = ConvertTo-BigIntegerBE (Invoke-AesEcbRaw -Key $Key -Data (New-Object byte[] 16))

    $j0 = New-Object byte[] 16
    [Array]::Copy($Nonce, 0, $j0, 0, 12)
    $j0[15] = 1

    $s = Get-GHash -H $h -Aad $Aad -Ciphertext $Ciphertext
    $mask = Invoke-AesEcbRaw -Key $Key -Data $j0
    $calc = New-Object byte[] 16
    for ($i = 0; $i -lt 16; $i++) { $calc[$i] = [byte]($s[$i] -bxor $mask[$i]) }

    $diff = 0
    for ($i = 0; $i -lt 16; $i++) { $diff = $diff -bor ($calc[$i] -bxor $Tag[$i]) }
    if ($diff -ne 0) { throw 'AES-128-GCM: authentication tag mismatch' }

    # CTR keystream, counter starting at J0 + 1.
    return , (Invoke-Aes128CtrXor -Key $Key -CounterBlock $j0 -Data $Ciphertext)
}

# Decrypt a subscription-body response (body is base64, tag comes separately).
function Unprotect-HappResponseBody {
    param(
        [Parameter(Mandatory)][string]$Body,
        [Parameter(Mandatory)][string]$KeyId,
        [Parameter(Mandatory)][string]$Tag
    )

    $keyText = $script:AES_GCM_KEYS[$KeyId]
    if (-not $keyText) { throw "Unknown AES key id: $KeyId" }
    $key = [System.Text.Encoding]::ASCII.GetBytes($keyText)
    $iv = [System.Text.Encoding]::ASCII.GetBytes('kkkkkkkkkkkk')
    $ct = ConvertFrom-Base64Flexible $Body
    $tagBytes = ConvertFrom-Base64Flexible $Tag
    $plain = Invoke-Aes128GcmDecrypt -Key $key -Nonce $iv -Ciphertext $ct -Tag $tagBytes
    return [System.Text.Encoding]::UTF8.GetString($plain)
}

# ---------------------------------------------------------------------------
# Happ / v2RayTun link handling
# ---------------------------------------------------------------------------

$script:HappPrefixes = @(
    @{ Prefix = 'happ://crypt5/'; Mode = 'crypt5' }
    @{ Prefix = 'happ://crypt4/'; Mode = 'crypt4' }
    @{ Prefix = 'happ://crypt3/'; Mode = 'crypt3' }
    @{ Prefix = 'happ://crypt2/'; Mode = 'crypt2' }
    @{ Prefix = 'happ://crypt/';  Mode = 'crypt'  }
)

function Test-PrefixCI {
    param([string]$Text, [string]$Prefix)
    return $Text.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-LinkKind {
    param([Parameter(Mandatory)][string]$Link)

    $t = $Link.Trim()
    if (Test-PrefixCI $t 'v2raytun://crypt/') {
        return [pscustomobject]@{ Kind = 'v2raytun'; Mode = 'v2raytun'; Payload = $t.Substring('v2raytun://crypt/'.Length) }
    }
    foreach ($p in $script:HappPrefixes) {
        if (Test-PrefixCI $t $p.Prefix) {
            return [pscustomobject]@{ Kind = 'happ'; Mode = $p.Mode; Payload = $t.Substring($p.Prefix.Length) }
        }
    }
    return [pscustomobject]@{ Kind = 'plain'; Mode = $null; Payload = $t }
}

function Get-Crypt5Marker {
    param([Parameter(Mandatory)][string]$Payload)

    $shuffled = Switch-BlockPairs (Get-AsciiBytes $Payload)
    if ($shuffled.Length -lt 8) { return $null }
    $n = $shuffled.Length
    return [System.Text.Encoding]::ASCII.GetString(
        (Join-ByteArrays @((Get-ByteRange $shuffled 0 4), (Get-ByteRange $shuffled ($n - 4) 4))))
}

function ConvertFrom-HappCryptLegacy {
    param([int]$Ordinal, [string]$Payload)

    $rsa = New-RsaFromBase64 -Base64 $script:PKCS1_KEYS[$Ordinal]
    $ct = ConvertFrom-Base64Flexible $Payload
    if ($ct.Length -eq 0) { throw 'crypt: empty ciphertext' }
    $block = [int]($rsa.KeySize / 8)
    if ($ct.Length % $block -ne 0) { throw "crypt: ciphertext length $($ct.Length) is not a multiple of $block" }

    $parts = New-Object System.Collections.Generic.List[byte[]]
    for ($off = 0; $off -lt $ct.Length; $off += $block) {
        $chunk = Get-ByteRange $ct $off $block
        $parts.Add((Invoke-RsaDecryptPkcs1 -Key $rsa -Ciphertext $chunk))
    }
    $plain = Join-ByteArrays $parts.ToArray()
    return [System.Text.Encoding]::UTF8.GetString($plain)
}

function ConvertFrom-Crypt5Body {
    param(
        [Parameter(Mandatory)][byte[]]$Body,
        [Parameter(Mandatory)][System.Security.Cryptography.RSA]$Key,
        [Parameter(Mandatory)][bool]$Salted
    )

    $nonce = Get-ByteRange $Body 0 12
    if ($Salted) {
        if ($Body.Length -lt 22) { throw 'crypt5: salted header too short' }
        $salt = Get-ByteRange $Body 14 8
        $lenStart = 22
    }
    else {
        $salt = $null
        $lenStart = 12
    }

    $rest = Get-ByteRange $Body $lenStart ($Body.Length - $lenStart)
    $digits = 0
    while ($digits -lt $rest.Length -and $rest[$digits] -ge 0x30 -and $rest[$digits] -le 0x39) { $digits++ }
    if ($digits -eq 0) { throw 'crypt5: segment length missing' }

    $segLen = 0
    for ($i = 0; $i -lt $digits; $i++) { $segLen = $segLen * 10 + ($rest[$i] - 0x30) }
    if ($rest.Length -lt $digits + 1) { throw 'crypt5: segment truncated' }

    # rest = digits + one separator byte + url segment + RSA blob
    $urlB64 = Get-ByteRange $rest ($digits + 1) $segLen
    $rsaStart = $digits + 1 + $segLen
    if ($rsaStart -gt $rest.Length) { throw 'crypt5: RSA blob truncated' }
    $rsaCipher = Get-ByteRange $rest $rsaStart ($rest.Length - $rsaStart)

    $rsaPlain = Invoke-RsaDecryptPkcs1 -Key $Key -Ciphertext (ConvertFrom-Base64Flexible ([System.Text.Encoding]::ASCII.GetString($rsaCipher)))
    $rsaValue = ConvertFrom-Base64Flexible ([System.Text.Encoding]::ASCII.GetString((Switch-BytePairs $rsaPlain)))
    if ($rsaValue.Length -ne 32) { throw "crypt5: unexpected ChaCha key length $($rsaValue.Length)" }

    if ($Salted) {
        $chachaKey = New-Object byte[] 32
        for ($i = 0; $i -lt 32; $i++) { $chachaKey[$i] = [byte]($rsaValue[$i] -bxor $salt[$i % 8]) }
    }
    else {
        $chachaKey = $rsaValue
    }

    $ct = ConvertFrom-Base64Flexible ([System.Text.Encoding]::ASCII.GetString($urlB64))
    $intermediate = Invoke-Chacha20Poly1305Decrypt -Key $chachaKey -Nonce $nonce -CiphertextWithTag $ct
    $finalBytes = ConvertFrom-Base64Flexible ([System.Text.Encoding]::ASCII.GetString((Switch-BytePairs $intermediate)))
    return [System.Text.Encoding]::UTF8.GetString($finalBytes)
}

function ConvertFrom-HappCrypt5 {
    param([Parameter(Mandatory)][string]$Payload)

    $shuffled = Switch-BlockPairs (Get-AsciiBytes $Payload)
    if ($shuffled.Length -lt 8) { throw 'crypt5: payload too short' }
    $n = $shuffled.Length
    $marker = [System.Text.Encoding]::ASCII.GetString(
        (Join-ByteArrays @((Get-ByteRange $shuffled 0 4), (Get-ByteRange $shuffled ($n - 4) 4))))
    $body = Get-ByteRange $shuffled 4 ($n - 8)
    if ($body.Length -lt 13) { throw 'crypt5: body too short' }

    $keyB64 = $script:CRYPT5_KEYS[$marker]
    if (-not $keyB64) { throw "crypt5: unknown key marker '$marker'" }
    $rsa = New-RsaFromBase64 -Base64 $keyB64 -Pkcs8

    # In the salted layout body[12] is the first byte of a letter-only tag,
    # so a digit there means the legacy layout.
    $preferSalted = -not ($body[12] -ge 0x30 -and $body[12] -le 0x39)
    $layouts = if ($preferSalted) { @($true, $false) } else { @($false, $true) }

    $lastErrors = New-Object System.Collections.Generic.List[string]
    foreach ($salted in $layouts) {
        try { return (ConvertFrom-Crypt5Body -Body $body -Key $rsa -Salted $salted) }
        catch { $lastErrors.Add("salted=$salted : $($_.Exception.Message)") }
    }
    throw ("crypt5: decryption failed [{0}]" -f ($lastErrors -join ' | '))
}

# Try every embedded v2RayTun key; accept only a plausible scheme:// link.
function ConvertFrom-V2RayTun {
    param([Parameter(Mandatory)][string]$Payload)

    $ct = ConvertFrom-Base64Flexible $Payload
    $lastError = $null
    foreach ($name in @('crypt3', 'crypt4', 'key3')) {
        try {
            $rsa = New-RsaFromBase64 -Base64 $script:V2_KEYS[$name] -Pkcs8
            $block = [int]($rsa.KeySize / 8)
            if ($ct.Length -eq 0 -or $ct.Length % $block -ne 0) { continue }
            $parts = New-Object System.Collections.Generic.List[byte[]]
            for ($off = 0; $off -lt $ct.Length; $off += $block) {
                $parts.Add((Invoke-RsaDecryptPkcs1 -Key $rsa -Ciphertext (Get-ByteRange $ct $off $block)))
            }
            $text = [System.Text.Encoding]::UTF8.GetString((Join-ByteArrays $parts.ToArray())).Trim()
            if ($text -match '^[A-Za-z][A-Za-z0-9+.\-]*://\S+$') { return $text }
        }
        catch { $lastError = $_ }
    }
    throw ("v2raytun: no embedded key decrypted the payload" + $(if ($lastError) { " ($($lastError.Exception.Message))" } else { '' }))
}

function ConvertFrom-PercentEncoding {
    param([Parameter(Mandatory)][string]$Text)
    return [System.Uri]::UnescapeDataString($Text)
}

function Test-SchemeLink {
    param([string]$Text)
    return $Text -match '^[A-Za-z][A-Za-z0-9+.\-]*://\S'
}

# Resolve happ://add/, v2raytun://import/, incy://add|import and links embedded
# inside an https:// URL down to the real inner link.
function Resolve-HappLink {
    param([Parameter(Mandatory)][string]$Link)

    $cur = $Link.Trim()

    foreach ($wrapper in @('happ://add/', 'v2raytun://import/', 'incy://add/', 'incy://import/')) {
        if (Test-PrefixCI $cur $wrapper) {
            $rest = $cur.Substring($wrapper.Length)
            if ($rest.Contains('%')) { $rest = ConvertFrom-PercentEncoding $rest }
            if (Test-SchemeLink $rest) { return $rest.Trim() }
            try {
                $decoded = [System.Text.Encoding]::UTF8.GetString((ConvertFrom-Base64Flexible $rest))
                if (Test-SchemeLink $decoded) { return $decoded.Trim() }
            }
            catch { }
            return $rest.Trim()
        }
    }

    if (Test-PrefixCI $cur 'http://' -or (Test-PrefixCI $cur 'https://')) {
        $scan = $cur
        for ($depth = 0; $depth -lt 3; $depth++) {
            $idx = $scan.IndexOf('happ://', [System.StringComparison]::OrdinalIgnoreCase)
            if ($idx -lt 0) { $idx = $scan.IndexOf('v2raytun://', [System.StringComparison]::OrdinalIgnoreCase) }
            if ($idx -lt 0) { $idx = $scan.IndexOf('incy://', [System.StringComparison]::OrdinalIgnoreCase) }
            if ($idx -ge 0) {
                $candidate = $scan.Substring($idx)
                foreach ($sep in @(' ', '&', '#', '"', "'", '<', '>')) {
                    $cut = $candidate.IndexOf($sep)
                    if ($cut -ge 0) { $candidate = $candidate.Substring(0, $cut) }
                }
                $candidate = ConvertFrom-PercentEncoding $candidate
                if (Test-SchemeLink $candidate) { return $candidate }
            }
            if (-not $scan.Contains('%')) { break }
            $scan = ConvertFrom-PercentEncoding $scan
        }
    }

    return $cur
}

# Classify a link without decrypting it.
function Get-HappLinkInfo {
    param([Parameter(Mandatory)][string]$Link)

    $resolved = Resolve-HappLink -Link $Link
    $info = Get-LinkKind -Link $resolved
    $marker = $null
    if ($info.Mode -eq 'crypt5') { $marker = Get-Crypt5Marker -Payload $info.Payload }
    return [pscustomobject]@{
        Input        = $Link
        ResolvedLink = $resolved
        Kind         = $info.Kind
        Mode         = $info.Mode
        PayloadLength = if ($info.Payload) { $info.Payload.Length } else { 0 }
        Crypt5Marker = $marker
    }
}

# Decrypt one link. Returns the plaintext URL (or the non-encrypted input as-is).
function Unprotect-HappLink {
    param(
        [Parameter(Mandatory, ValueFromPipeline)][string]$Link,
        [switch]$Detailed
    )

    process {
        $resolved = Resolve-HappLink -Link $Link
        $info = Get-LinkKind -Link $resolved

        switch ($info.Kind) {
            'happ' {
                $plain = if ($info.Mode -eq 'crypt5') {
                    ConvertFrom-HappCrypt5 -Payload $info.Payload
                }
                else {
                    $ordinal = [array]::IndexOf(@('crypt', 'crypt2', 'crypt3', 'crypt4'), $info.Mode)
                    ConvertFrom-HappCryptLegacy -Ordinal $ordinal -Payload $info.Payload
                }
            }
            'v2raytun' { $plain = ConvertFrom-V2RayTun -Payload $info.Payload }
            default {
                $plain = $resolved
            }
        }

        if ($Detailed) {
            return [pscustomobject]@{
                Input        = $Link
                ResolvedLink = $resolved
                Kind         = $info.Kind
                Mode         = $info.Mode
                Plaintext    = $plain
            }
        }
        return $plain
    }
}

# ---------------------------------------------------------------------------
# Self-test: crypto primitives against published vectors + full round-trip.
# ---------------------------------------------------------------------------

function Invoke-HappSelfTest {
    param([string]$VectorFile)

    $results = New-Object System.Collections.Generic.List[object]
    function Add-Result([string]$Name, [bool]$Ok, [string]$Detail) {
        $results.Add([pscustomobject]@{ Test = $Name; Passed = $Ok; Detail = $Detail })
    }

    # --- AES-128-GCM: NIST GCM spec test case 1 (empty plaintext) ---
    try {
        $key = [byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $iv = [byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $tag = [byte[]](0x58, 0xE2, 0xFC, 0xCE, 0xFA, 0x7E, 0x30, 0x61, 0x36, 0x7F, 0x1D, 0x57, 0xA4, 0xE7, 0x45, 0x5A)
        $pt = Invoke-Aes128GcmDecrypt -Key $key -Nonce $iv -Ciphertext ([byte[]]@()) -Tag $tag
        Add-Result 'AES-128-GCM NIST case 1' ($pt.Length -eq 0) 'empty plaintext authenticates'
    }
    catch { Add-Result 'AES-128-GCM NIST case 1' $false $_.Exception.Message }

    # --- AES-128-GCM: NIST GCM spec test case 2 (one zero block) ---
    try {
        $key = [byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $iv = [byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        $ct = [byte[]](0x03, 0x88, 0xda, 0xce, 0x60, 0xb6, 0xa3, 0x92, 0xf3, 0x28, 0xc2, 0xb9, 0x71, 0xb2, 0xfe, 0x78)
        $tag = [byte[]](0xab, 0x6e, 0x47, 0xd4, 0x2c, 0xec, 0x13, 0xbd, 0xf5, 0x3a, 0x67, 0xb2, 0x12, 0x57, 0xbd, 0xdf)
        $pt = Invoke-Aes128GcmDecrypt -Key $key -Nonce $iv -Ciphertext $ct -Tag $tag
        $ok = ($pt.Length -eq 16) -and ($pt[0] -eq 0) -and ($pt[15] -eq 0)
        Add-Result 'AES-128-GCM NIST case 2' $ok 'one zero block authenticates'
    }
    catch { Add-Result 'AES-128-GCM NIST case 2' $false $_.Exception.Message }

    # --- ChaCha20-Poly1305: RFC 8439 section 2.8.2 (with AAD) ---
    try {
        $key   = ConvertFrom-HexString '808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f'
        $nonce = ConvertFrom-HexString '070000004041424344454647'
        $aad   = ConvertFrom-HexString '50515253c0c1c2c3c4c5c6c7'
        $msg   = [System.Text.Encoding]::ASCII.GetBytes("Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.")
        $ct    = ConvertFrom-HexString 'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b6116'
        $tag   = ConvertFrom-HexString '1ae10b594f09e26a7e902ecbd0600691'
        $plain = Invoke-Chacha20Poly1305Decrypt -Key $key -Nonce $nonce -Aad $aad `
                    -CiphertextWithTag (Join-ByteArrays @($ct, $tag))
        $ok = ([System.Text.Encoding]::ASCII.GetString($plain) -eq [System.Text.Encoding]::ASCII.GetString($msg))
        Add-Result 'ChaCha20-Poly1305 RFC 8439 2.8.2' $ok 'published ciphertext + tag, with AAD'
    }
    catch { Add-Result 'ChaCha20-Poly1305 RFC 8439 2.8.2' $false $_.Exception.Message }

    # --- End-to-end vectors produced by the reference hpwnr binary ---
    if ($VectorFile -and (Test-Path -LiteralPath $VectorFile)) {
        $vectors = Get-Content -LiteralPath $VectorFile -Raw | ConvertFrom-Json
        foreach ($v in $vectors) {
            try {
                $got = Unprotect-HappLink -Link $v.link
                $ok = ($got -eq $v.plain)
                Add-Result "vector $($v.mode)" $ok $(if ($ok) { 'ok' } else { "got: $got" })
            }
            catch { Add-Result "vector $($v.mode)" $false $_.Exception.Message }
        }
    }

    $passed = @($results | Where-Object Passed).Count
    $failed = $results.Count - $passed
    Write-Host ''
    Write-Host "Self-test: $passed passed, $failed failed" -ForegroundColor $(if ($failed -eq 0) { 'Green' } else { 'Red' })
    foreach ($r in $results) {
        $color = if ($r.Passed) { 'Green' } else { 'Red' }
        Write-Host ("  [{0}] {1,-40} {2}" -f $(if ($r.Passed) { 'ok' } else { 'FAIL' }), $r.Test, $r.Detail) -ForegroundColor $color
    }
    return ($failed -eq 0)
}

Set-Alias -Name Decrypt-HappLink -Value Unprotect-HappLink

Export-ModuleMember -Function @(
    'Unprotect-HappLink',
    'Resolve-HappLink',
    'Get-HappLinkInfo',
    'Unprotect-HappResponseBody',
    'Invoke-HappSelfTest',
    'ConvertFrom-Base64Flexible',
    'Invoke-Aes128GcmDecrypt',
    'Invoke-Chacha20Poly1305Decrypt',
    'Get-Poly1305Tag'
) -Alias @('Decrypt-HappLink')
# Install the MapleHarness binaries on Windows from GitHub Releases.
#
#   irm https://raw.githubusercontent.com/kinncj/maple-harness-dist/main/install.ps1 | iex
#
#   .\install.ps1 -InstallLocation "C:\tools"
#
# Release-based install needs a published repository with releases; until
# there is one, build from source (`make build`, `make dist/app`; see
# docs/install.md). No credential is needed for a public release repository,
# which is the default. A private one, or one with no release yet, answers
# 404 to an anonymous request, and that looks like "no such release"; when a
# download fails and there is no credential, the error says so.
# The gh CLI is used automatically when present and logged in
# (it resolves release assets by name); GITHUB_TOKEN is honored as a
# fallback for scripting or a private fork. The token path uses
# Invoke-RestMethod, which deserializes the payload properly rather than
# by string matching — a release asset's nested "uploader" object carries
# URL templates with braces that a hand-rolled parser can choke on.
#
# Every release is signed. SHA256SUMS is checked against the project's
# Ed25519 release key (built into this script and the binaries) before any
# hash in it is trusted, and the install is refused when that cannot be done.
# Windows has no built-in Ed25519, so this uses openssl.exe (OpenSSL 3, e.g.
# the one that ships with Git for Windows) or an already-installed
# maple-harness.exe; with neither, it stops and says how to proceed. NOTE: this
# part of the script has not been run on Windows. See https://kinncj.github.io/maple-harness/docs/install.html.
#
# Environment overrides (parameters win over all of them):
#   MAPLEHARNESS_VERSION   release tag to install (default: latest)
#   MAPLEHARNESS_BIN_DIR   install directory
#   MAPLEHARNESS_REPO      release owner/repo (default: kinncj/maple-harness-dist)
#   GITHUB_TOKEN            optional (or GH_TOKEN, or an authenticated `gh`): only for a private fork
#
# macOS and Linux: use scripts/install.sh.

[CmdletBinding()]
param(
    [string]$InstallLocation,
    [string]$Version,
    [string]$Repo,
    [switch]$Quiet,
    [switch]$SkipVerify,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$LASTEXITCODE = 0

$BinaryNames = @('maple-proxy', 'maple-harness')
$DefaultRepo = 'kinncj/maple-harness-dist'

# The keys releases are signed with, "name=base64 Ed25519 public key". Must
# match common/pkg/selfupdate/keys.go and scripts/install.sh. The placeholder
# is a real key whose private half does not exist, so until the project's key
# replaces it nothing verifies and this script refuses to install.
$DefaultReleaseKeys = 'PLACEHOLDER-not-a-release-key=kdIYytfg0VNDBAGp4Lco4AjgX+p/7m/mdJsFcSjO5K0='

function Write-Banner {
    if ($Quiet) { return }
    $logo = @'
███╗   ███╗ █████╗ ██████╗ ██╗     ███████╗
████╗ ████║██╔══██╗██╔══██╗██║     ██╔════╝
██╔████╔██║███████║██████╔╝██║     █████╗  
██║╚██╔╝██║██╔══██║██╔═══╝ ██║     ██╔══╝  
██║ ╚═╝ ██║██║  ██║██║     ███████╗███████╗
╚═╝     ╚═╝╚═╝  ╚═╝╚═╝     ╚══════╝╚══════╝
            H A R N E S S
'@
    Write-Host ""
    Write-Host $logo -ForegroundColor DarkYellow
    Write-Host ""
}

function Write-Step { param([string]$Message) Write-Host "-> $Message" }
function Write-Info { param([string]$Message) Write-Host "   $Message" }

# Windows PowerShell 5.1 turns anything a native program writes to stderr into an error record, and
# $ErrorActionPreference = 'Stop' makes that fatal: a gh that is not signed in, or that prints an update
# notice, stopped the installer. Native programs run with 'Continue' and are judged by their exit code.
function Invoke-Native {
    param([scriptblock]$Command)
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command } finally { $ErrorActionPreference = $saved }
}

function Fail {
    param([string]$Message)
    Write-Host ''
    [Console]::Error.WriteLine("error: $Message")
    exit 1
}

function Show-Usage {
    Write-Host @"
Install the MapleHarness binaries.

  -InstallLocation DIR   where to put the binaries
                         (default: %LOCALAPPDATA%\Programs\MapleHarness)
  -Version TAG           release tag to install (default: latest)
  -Repo OWNER/NAME       source repository (default: $DefaultRepo)
  -Quiet                 suppress the logo
  -SkipVerify            install even if the release signature cannot be checked
                         (checksums are still enforced). Not recommended.
  -Help                  this message

Environment:
  MAPLEHARNESS_VERSION   release tag
  MAPLEHARNESS_BIN_DIR   install directory
  MAPLEHARNESS_REPO      owner/repo to install from
  MAPLEHARNESS_RELEASE_KEYS  trusted release keys (name=base64, comma separated)
  GITHUB_TOKEN            optional (or GH_TOKEN, or an authenticated gh);
                          only needed for a private repository
"@
}

if ($Help) { Show-Usage; exit 0 }

Write-Banner

function Resolve-Setting {
    param([string]$Value, [string]$EnvName, [string]$Default)
    if (-not [string]::IsNullOrWhiteSpace($Value)) { return $Value }
    $fromEnv = [Environment]::GetEnvironmentVariable($EnvName)
    if (-not [string]::IsNullOrWhiteSpace($fromEnv)) { return $fromEnv }
    return $Default
}

$Repo = Resolve-Setting $Repo 'MAPLEHARNESS_REPO' $DefaultRepo
$Version = Resolve-Setting $Version 'MAPLEHARNESS_VERSION' 'latest'
$InstallLocation = Resolve-Setting $InstallLocation 'MAPLEHARNESS_BIN_DIR' `
    (Join-Path $env:LOCALAPPDATA 'Programs\MapleHarness')

$Token = [Environment]::GetEnvironmentVariable('GITHUB_TOKEN')
if (-not $Token) { $Token = [Environment]::GetEnvironmentVariable('GH_TOKEN') }

# Windows PowerShell 5.1 negotiates whatever SecurityProtocol the machine
# policy left behind, which on older images predates TLS 1.2;
# api.github.com has required it since 2018. PowerShell 7 needs no help.
if ($PSVersionTable.PSVersion.Major -lt 6) {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}

# Test-only override, so this script's tests can drive the token path
# against a local stub without touching the network.
$ApiBase = Resolve-Setting '' 'MAPLEHARNESS_API' 'https://api.github.com'

# ---------------------------------------------------------------------------
# Platform
# ---------------------------------------------------------------------------
# The release publishes windows/amd64 only. Windows on ARM runs x64
# binaries through emulation, so this is a note, not a refusal.
$Arch = 'amd64'
$hostArch = [Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITECTURE')
if ($hostArch -and $hostArch -notmatch '^(AMD64|x86)$') {
    Write-Info "note: $hostArch host; installing the amd64 build, which Windows will emulate."
}

# ---------------------------------------------------------------------------
# Auth — optional
# ---------------------------------------------------------------------------
# An authenticated gh, or a token, is used when present and never demanded:
# the default repository is public. GitHub answers 404 for a private
# repository and for a release that does not exist alike, so what a missing
# credential means is explained at the failed download, not before it.
$UseGh = $false
if (Get-Command gh -ErrorAction SilentlyContinue) {
    Invoke-Native { & gh auth status *> $null }
    $UseGh = ($LASTEXITCODE -eq 0)
}

function Get-NoCredentialHint {
    if ($UseGh -or $Token) { return '' }
    return @"


  GitHub answers 404 both for a release that does not exist and for a
  private repository you cannot see. If $Repo is private, sign in with
  'gh auth login' or set `$env:GITHUB_TOKEN and run this again. If no release
  has been published yet, build from source instead: make build (or make dist/app).
"@
}

$Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('maple-install-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $Tmp -Force | Out-Null

# Get-Asset downloads one release asset by name, or throws if the release
# does not carry it. Prefers gh, then an unauthenticated download (works
# for this public repo's releases), then falls back to GITHUB_TOKEN
# against the API asset endpoint for a private fork.
function Get-Asset {
    param([string]$Name, [string]$Destination)

    if ($UseGh) {
        if ($Version -eq 'latest') {
            Invoke-Native { & gh release download --repo $Repo --pattern $Name --output $Destination --clobber 2>$null }
        } else {
            Invoke-Native { & gh release download $Version --repo $Repo --pattern $Name --output $Destination --clobber 2>$null }
        }
        if ($LASTEXITCODE -eq 0) { return }
    }

    $publicUrl = if ($Version -eq 'latest') {
        "https://github.com/$Repo/releases/latest/download/$Name"
    } else {
        "https://github.com/$Repo/releases/download/$Version/$Name"
    }
    try {
        Invoke-WebRequest -Uri $publicUrl -OutFile $Destination -UseBasicParsing
        return
    } catch {
        if ([string]::IsNullOrWhiteSpace($Token)) { throw }
    }

    $releaseUrl = if ($Version -eq 'latest') {
        "$ApiBase/repos/$Repo/releases/latest"
    } else {
        "$ApiBase/repos/$Repo/releases/tags/$Version"
    }
    $headers = @{
        Authorization          = "Bearer $Token"
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    $release = Invoke-RestMethod -Uri $releaseUrl -Headers $headers -UseBasicParsing
    $asset = $release.assets | Where-Object { $_.name -eq $Name } | Select-Object -First 1
    if (-not $asset) { throw "no asset named $Name" }

    $download = @{ Authorization = "Bearer $Token"; Accept = 'application/octet-stream' }
    Invoke-WebRequest -Uri "$ApiBase/repos/$Repo/releases/assets/$($asset.id)" `
        -Headers $download -OutFile $Destination -UseBasicParsing
}

# GitHub's "latest release" never includes pre-releases, so until there is a stable release it
# answers 404. In that case install the newest release of any kind, and say so.
if ($Version -eq 'latest') {
    try {
        # The web page redirects to the release list when there is no stable release; the API answers 404.
        Invoke-RestMethod -Uri "$ApiBase/repos/$Repo/releases/latest" -UseBasicParsing | Out-Null
    } catch {
        try {
            $newest = Invoke-RestMethod -Uri "$ApiBase/repos/$Repo/releases?per_page=1" -UseBasicParsing
            $first = @($newest)[0]
            if ($first -and $first.tag_name) {
                $Version = $first.tag_name
                Write-Info "there is no stable release yet, so this installs the newest pre-release, $Version"
            }
        } catch { }
    }
}

try {
    Write-Host ''
    Write-Host 'MapleHarness'
    Write-Host "$Repo $Version (windows/$Arch)"
    Write-Host ''

    # -----------------------------------------------------------------------
    # Download
    # -----------------------------------------------------------------------
    $downloaded = @{}
    foreach ($bin in $BinaryNames) {
        $asset = "${bin}_windows_${Arch}.exe"
        Write-Step "Downloading $asset"
        $path = Join-Path $Tmp $asset
        try {
            Get-Asset -Name $asset -Destination $path
        } catch {
            $why = $_.Exception.Message
            Fail @"
could not download $asset from release $Version of $Repo.

  The error was: $why

  If that is a network, proxy or TLS error, the download itself failed: check
  that this machine can reach github.com and release-assets.githubusercontent.com
  (the address GitHub sends release downloads to). If it is a 404, the release
  does not have this file, or it is still publishing. List what it does have:

    gh release view $Version --repo $Repo$(Get-NoCredentialHint)
"@
        }
        $downloaded[$bin] = $path
    }

    # -----------------------------------------------------------------------
    # Verify the signature on SHA256SUMS, then the checksums. A release with
    # no SHA256SUMS is indistinguishable from one whose manifest an attacker
    # removed, so both are refusals. The signed message is
    # "maple-harness-release-v1\n" + tag + "\n" + the exact bytes of SHA256SUMS.
    # -----------------------------------------------------------------------
    $sumsPath = Join-Path $Tmp 'SHA256SUMS'
    try {
        Get-Asset -Name 'SHA256SUMS' -Destination $sumsPath
    } catch {
        Fail 'this release publishes no SHA256SUMS; refusing to install unverified binaries.'
    }

    Write-Step 'Verifying the release signature'
    # The hybrid (Ed25519 + ML-DSA-65) signature first; SHA256SUMS.sig is the older, Ed25519-only one.
    $sigPath = Join-Path $Tmp 'SHA256SUMS.hybrid.sig'
    $haveSig = $true
    try { Get-Asset -Name 'SHA256SUMS.hybrid.sig' -Destination $sigPath } catch { $haveSig = $false }
    if (-not $haveSig) {
        $sigPath = Join-Path $Tmp 'SHA256SUMS.sig'
        $haveSig = $true
        try { Get-Asset -Name 'SHA256SUMS.sig' -Destination $sigPath } catch { $haveSig = $false }
    }

    function Get-KeyId {
        param([byte[]]$Raw)
        $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($Raw)
        return (($hash[0..7] | ForEach-Object { $_.ToString('x2') }) -join '')
    }

    # Find an openssl.exe that can verify raw Ed25519, by proving it can.
    function Find-Ed25519OpenSsl {
        $cands = @()
        $onPath = Get-Command openssl -ErrorAction SilentlyContinue
        if ($onPath) { $cands += $onPath.Source }
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($root) { $cands += (Join-Path $root 'Git\usr\bin\openssl.exe') }
        }
        foreach ($c in $cands) {
            if (-not (Test-Path -LiteralPath $c)) { continue }
            $d = Join-Path $Tmp ('probe-' + [Guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $d | Out-Null
            try {
                Invoke-Native { & $c genpkey -algorithm ed25519 -out (Join-Path $d 'k.pem') *> $null }
                if ($LASTEXITCODE -ne 0) { continue }
                [IO.File]::WriteAllBytes((Join-Path $d 'm'), [byte[]](120))
                Invoke-Native { & $c pkeyutl -sign -inkey (Join-Path $d 'k.pem') -rawin -in (Join-Path $d 'm') -out (Join-Path $d 's') *> $null }
                if ($LASTEXITCODE -ne 0) { continue }
                Invoke-Native { & $c pkeyutl -verify -inkey (Join-Path $d 'k.pem') -rawin -in (Join-Path $d 'm') -sigfile (Join-Path $d 's') *> $null }
                if ($LASTEXITCODE -eq 0) { return $c }
            } finally { Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue }
        }
        return $null
    }

    # Find an openssl.exe that can verify ML-DSA-65 (OpenSSL 3.5 or newer), by proving it can.
    function Find-MlDsaOpenSsl {
        $cands = @()
        $onPath = Get-Command openssl -ErrorAction SilentlyContinue
        if ($onPath) { $cands += $onPath.Source }
        foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($root) { $cands += (Join-Path $root 'Git\usr\bin\openssl.exe') }
        }
        foreach ($c in $cands) {
            if (-not (Test-Path -LiteralPath $c)) { continue }
            $d = Join-Path $Tmp ('probe-' + [Guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $d | Out-Null
            try {
                Invoke-Native { & $c genpkey -algorithm ML-DSA-65 -out (Join-Path $d 'k.pem') *> $null }
                if ($LASTEXITCODE -ne 0) { continue }
                [IO.File]::WriteAllBytes((Join-Path $d 'm'), [byte[]](120))
                Invoke-Native { & $c pkeyutl -sign -inkey (Join-Path $d 'k.pem') -rawin -in (Join-Path $d 'm') -pkeyopt context-string:t -out (Join-Path $d 's') *> $null }
                if ($LASTEXITCODE -ne 0) { continue }
                Invoke-Native { & $c pkeyutl -verify -inkey (Join-Path $d 'k.pem') -rawin -in (Join-Path $d 'm') -pkeyopt context-string:t -sigfile (Join-Path $d 's') *> $null }
                if ($LASTEXITCODE -eq 0) { return $c }
            } finally { Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue }
        }
        return $null
    }

    $signed = $false
    $signedHow = ''
    if ($haveSig) {
        $sigLines = @(Get-Content -Path $sigPath)
        $header = if ($sigLines.Count -ge 1) { $sigLines[0].Trim() } else { '' }
        if ($header -cne 'maple-harness-release-signature v1' -and $header -cne 'maple-harness-release-signature v2') {
            Fail 'the release signature has an unexpected header. Nothing has been installed.'
        }
        # Each field once, nothing unknown, names case-sensitive: as strict as the programs' own parser.
        $f = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach ($l in $sigLines | Select-Object -Skip 1) {
            if (-not $l.Trim()) { continue }
            $k, $v = $l -split ':', 2
            $k = $k.Trim()
            if ($f.ContainsKey($k) -or @('key', 'tag', 'sig', 'mldsa65') -cnotcontains $k) {
                Fail 'the release signature has a repeated or unknown field. Nothing has been installed.'
            }
            $f[$k] = if ($v) { $v.Trim() } else { '' }
        }
        foreach ($k in @('key', 'tag', 'sig', 'mldsa65')) { if (-not $f.ContainsKey($k)) { $f[$k] = '' } }
        if (-not ($f['key'] -and $f['tag'] -and $f['sig'])) { Fail 'the release signature is incomplete. Nothing has been installed.' }
        if ($header -ceq 'maple-harness-release-signature v2' -and -not $f['mldsa65']) { Fail 'the hybrid release signature has no ML-DSA part. Nothing has been installed.' }
        if ($header -ceq 'maple-harness-release-signature v1' -and $f['mldsa65']) { Fail 'the release signature is malformed (an ML-DSA part in a v1 file). Nothing has been installed.' }
        # Nothing from the file reaches the console or a command before it has a strict shape.
        if ($f['key'] -cnotmatch '^[0-9a-f]{16}$') { Fail 'the release signature names no valid key id. Nothing has been installed.' }
        if ($f['tag'] -cnotmatch '^v?[0-9A-Za-z][0-9A-Za-z.+-]{0,63}$') { Fail 'the release signature names no valid release. Nothing has been installed.' }
        # Ed25519: 64 bytes (88 base64 characters); ML-DSA-65: 3309 bytes (4412).
        if ($f['sig'] -cnotmatch '^[A-Za-z0-9+/]{86}==$') { Fail 'the Ed25519 signature has the wrong shape. Nothing has been installed.' }
        if ($f['mldsa65'] -and $f['mldsa65'] -cnotmatch '^[A-Za-z0-9+/]{4412}$') { Fail 'the ML-DSA-65 signature has the wrong shape. Nothing has been installed.' }
        if ($Version -ne 'latest' -and $f['tag'] -ne $Version) {
            Fail "the signature is for release $($f['tag']), not ${Version}: it was moved from another release. Nothing has been installed."
        }

        $ring = Resolve-Setting '' 'MAPLEHARNESS_RELEASE_KEYS' $DefaultReleaseKeys
        $pubB64 = $null; $pqB64 = $null; $keyName = $null
        $seenIds = @{}
        foreach ($entry in ($ring -split '[,\r\n]')) {
            $entry = $entry.Trim(); if (-not $entry) { continue }
            if ($entry.Contains('=')) { $name, $b64 = $entry -split '=', 2 } else { $name = 'key'; $b64 = $entry }
            # A hybrid key is "<Ed25519 base64>:<ML-DSA-65 base64>" (":" is not in base64).
            $pq = $null
            if ($b64.Contains(':')) { $b64, $pq = $b64 -split ':', 2 }
            try { $raw = [Convert]::FromBase64String($b64) } catch { continue }
            $id = Get-KeyId $raw
            # Each key once: one listed twice (once without its ML-DSA half) is refused.
            if ($seenIds.ContainsKey($id)) { Fail "release key $id is listed twice in the trusted keys: give each key once, with both halves. Nothing has been installed." }
            $seenIds[$id] = $true
            if ($id -ceq $f['key'] -and -not $pubB64) { $pubB64 = $b64; $pqB64 = $pq; $keyName = $name }
        }
        if (-not $pubB64) {
            if ($ring -like '*PLACEHOLDER-not-a-release-key*') {
                Fail @"
this installer has no release key yet (it carries a placeholder), so it cannot verify anything.

  Get the installer from the release you are installing, or see
  https://kinncj.github.io/maple-harness/docs/install.html. Nothing has been installed.
"@
            }
            Fail "this release is signed by key $($f['key']), which this installer does not trust.`n`n  If the project rotated its key, get a newer installer. If you did not expect this, do not install. Nothing has been installed."
        }

        # A hybrid key is satisfied only by a hybrid signature: an Ed25519 one alone is refused.
        if ($pqB64 -and -not $f['mldsa65']) {
            Fail "this release carries only an Ed25519 signature, but its key is hybrid (Ed25519 and ML-DSA-65): both are needed.`n`n  Nothing has been installed. Do not use these files."
        }

        $msg = Join-Path $Tmp 'msg'
        $prefix = [Text.Encoding]::ASCII.GetBytes("maple-harness-release-v1`n$($f['tag'])`n")
        [IO.File]::WriteAllBytes($msg, $prefix + [IO.File]::ReadAllBytes($sumsPath))
        $sigBin = Join-Path $Tmp 'sig'
        try { [IO.File]::WriteAllBytes($sigBin, [Convert]::FromBase64String($f['sig'])) }
        catch { Fail 'the signature is not valid base64. Nothing has been installed.' }

        $ossl = Find-Ed25519OpenSsl
        if ($ossl) {
            # An Ed25519 public key in DER is a fixed 12-byte prefix and the 32 raw bytes.
            $der = [byte[]](0x30,0x2a,0x30,0x05,0x06,0x03,0x2b,0x65,0x70,0x03,0x21,0x00) + [Convert]::FromBase64String($pubB64)
            $pem = "-----BEGIN PUBLIC KEY-----`n" + [Convert]::ToBase64String($der) + "`n-----END PUBLIC KEY-----`n"
            $pemPath = Join-Path $Tmp 'pub.pem'
            [IO.File]::WriteAllText($pemPath, $pem)
            Invoke-Native { & $ossl pkeyutl -verify -pubin -inkey $pemPath -rawin -in $msg -sigfile $sigBin *> $null }
            if ($LASTEXITCODE -ne 0) {
                Fail "the signature on SHA256SUMS does NOT match. The release was altered after it was signed, or is not genuine.`n`n  Nothing has been installed. Do not use these files."
            }
            if ($pqB64) {
                # The ML-DSA-65 half, where this OpenSSL can (3.5 or newer): the same message, context "maple-harness-release".
                $pqOssl = Find-MlDsaOpenSsl
                if ($pqOssl) {
                    # An ML-DSA-65 public key in DER is a fixed 22-byte prefix and the 1952 raw bytes.
                    $pqDer = [byte[]](0x30,0x82,0x07,0xb2,0x30,0x0b,0x06,0x09,0x60,0x86,0x48,0x01,0x65,0x03,0x04,0x03,0x12,0x03,0x82,0x07,0xa1,0x00) + [Convert]::FromBase64String($pqB64)
                    $pqPem = "-----BEGIN PUBLIC KEY-----`n" + (([Convert]::ToBase64String($pqDer)) -replace '(.{64})', "`$1`n").TrimEnd() + "`n-----END PUBLIC KEY-----`n"
                    $pqPemPath = Join-Path $Tmp 'pq.pem'
                    [IO.File]::WriteAllText($pqPemPath, $pqPem)
                    $pqSigBin = Join-Path $Tmp 'pqsig'
                    try { [IO.File]::WriteAllBytes($pqSigBin, [Convert]::FromBase64String($f['mldsa65'])) }
                    catch { Fail 'the ML-DSA signature is not valid base64. Nothing has been installed.' }
                    Invoke-Native { & $pqOssl pkeyutl -verify -pubin -inkey $pqPemPath -rawin -in $msg -pkeyopt context-string:maple-harness-release -sigfile $pqSigBin *> $null }
                    if ($LASTEXITCODE -ne 0) {
                        Fail "the ML-DSA-65 signature on SHA256SUMS does NOT match. The release was altered after it was signed, or is not genuine.`n`n  Nothing has been installed. Do not use these files."
                    }
                    $signedHow = ' (Ed25519 + ML-DSA-65)'
                } else {
                    # An installed maple-harness from 4.0 checks both halves with its own keys; one from
                    # before cannot read the hybrid file, and its "no" means nothing here.
                    $existingPq = Join-Path $InstallLocation 'maple-harness.exe'
                    $pqViaInstalled = $false
                    if (Test-Path -LiteralPath $existingPq) {
                        Invoke-Native { & $existingPq update --verify-release $sumsPath --sig $sigPath --version $f['tag'] *> $null }
                        $pqViaInstalled = ($LASTEXITCODE -eq 0)
                    }
                    if ($pqViaInstalled) {
                        $signedHow = ' (Ed25519 + ML-DSA-65, the second via the installed maple-harness)'
                    } elseif ($env:MAPLEHARNESS_REQUIRE_MLDSA) {
                        Fail "the release's ML-DSA-65 signature cannot be checked here (OpenSSL 3.5 or newer is needed), and MAPLEHARNESS_REQUIRE_MLDSA is set.`n`n  Nothing has been installed. Install OpenSSL 3.5 or newer and run this again."
                    } else {
                        $signedHow = ' (Ed25519; this OpenSSL cannot check the ML-DSA-65 half, 3.5 or newer can)'
                    }
                }
            }
            $signed = $true
        } else {
            # Only an already-installed maple-harness may vouch: the one just
            # downloaded cannot vouch for itself.
            $existing = Join-Path $InstallLocation 'maple-harness.exe'
            if (Test-Path -LiteralPath $existing) {
                Invoke-Native { & $existing update --verify-release $sumsPath --sig $sigPath --version $f['tag'] *> $null }
                if ($LASTEXITCODE -ne 0) { Fail 'the installed maple-harness rejected the signature on SHA256SUMS. Nothing has been installed.' }
                $keyName = "$keyName (via the installed maple-harness)"
                $signed = $true
            }
        }
        if ($signed) { Write-Info "signed by $keyName for $($f['tag'])$signedHow" }
    }

    if (-not $signed) {
        if ($SkipVerify) {
            Write-Host '! the release signature was not checked; continuing because of -SkipVerify. The checksums still apply, but nothing proves they came from the project.'
        } elseif (-not $haveSig -and -not $env:MAPLEHARNESS_RELEASE_KEYS -and $DefaultReleaseKeys -like '*PLACEHOLDER-not-a-release-key*') {
            # No release key is embedded: this project does not sign, so the
            # checksums are what is verified.
            Write-Info 'this release is not signed; verifying its checksums only'
        } elseif (-not $haveSig) {
            Fail @"
this release is not signed (no SHA256SUMS.hybrid.sig), so its authenticity cannot be checked.

  Nothing has been installed. If you are sure about where you got it,
  -SkipVerify installs anyway (checksums are still enforced).
"@
        } else {
            Fail @"
cannot check the release signature: no OpenSSL 3 (openssl.exe) was found, and no maple-harness is installed yet to do it.

  Either:
    - install Git for Windows (it ships OpenSSL 3) or another OpenSSL 3 and run this again, or
    - verify by hand as https://kinncj.github.io/maple-harness/docs/install.html describes, then re-run with -SkipVerify.

  Nothing has been installed.
"@
        }
    }

    # Where SHA256SUMS comes from: the published repository's own release workflow attests it while
    # the release is a draft (SHA256SUMS.attestation.json, signed through GitHub, logged publicly by
    # Sigstore). With GitHub's gh 2.67 or newer installed, it is checked against that exact workflow
    # on main, no sign-in needed. From 3.0 every release has one, so for those (and for "latest") a
    # missing attestation is refused when gh can check it. Only for the published repository.
    $attestRepo = 'kinncj/maple-harness-dist'
    $attestId = "https://github.com/$attestRepo/.github/workflows/attest.yml@refs/heads/main"
    # Any case, without surrounding slashes or spaces, as GitHub reads it (-eq ignores case).
    if ($Repo.Trim().Trim('/') -eq $attestRepo) {
        $attPath = Join-Path $Tmp 'SHA256SUMS.attestation.json'
        $haveAtt = $true
        try { Get-Asset -Name 'SHA256SUMS.attestation.json' -Destination $attPath } catch { $haveAtt = $false }
        if ($haveAtt -and -not ((Test-Path -LiteralPath $attPath) -and (Get-Item -LiteralPath $attPath).Length -gt 0)) { $haveAtt = $false }
        # gh is there, knows attestations, and is 2.67.0 or newer (older ones could pass nothing).
        $ghAttests = $false
        if (Get-Command gh -ErrorAction SilentlyContinue) {
            $ghv = Invoke-Native { & gh --version 2>$null }
            if ("$ghv" -match 'gh version (\d+)\.(\d+)\.') {
                $maj = [int]$Matches[1]; $min = [int]$Matches[2]
                if ($maj -gt 2 -or ($maj -eq 2 -and $min -ge 67)) {
                    Invoke-Native { & gh attestation --help *> $null }
                    $ghAttests = ($LASTEXITCODE -eq 0)
                }
            }
        }
        # Every release from 3.0 has one: decided by the release's own tag, never by the word "latest".
        $rtag = if ($signed -and $f -and $f['tag']) { $f['tag'] } elseif ($Version -ne 'latest') { $Version } else { '' }
        if (-not $rtag) {
            try { $rtag = (Invoke-RestMethod -Uri "$ApiBase/repos/$Repo/releases/latest" -UseBasicParsing).tag_name } catch { $rtag = '' }
        }
        # Fails closed: only a tag that reads as a version below 3 is spared ("v9-x" or "V9.0.0" is
        # not); a tag that cannot be learnt at all (GitHub not answering) is not refused for that.
        $expected = $false
        if ("$rtag") {
            $expected = -not ("$rtag" -cmatch '^v?(\d+)' -and [int]$Matches[1] -lt 3)
        }
        $attestProblem = $null
        if (-not $ghAttests) {
            if ($haveAtt) { Write-Info "this release is attested; with GitHub's gh (2.67 or newer) installed, this installer checks that too" }
        } elseif (-not $haveAtt) {
            if ($expected) {
                $attestProblem = 'this release has no attestation of SHA256SUMS (SHA256SUMS.attestation.json), which every release from 3.0 has'
            } else {
                Write-Info "this release is from before attestations; its checksums and signature are what is checked"
            }
        } else {
            $aout = Invoke-Native { & gh attestation verify $sumsPath --repo $attestRepo --bundle $attPath --cert-identity $attestId --source-ref refs/heads/main --deny-self-hosted-runners 2>&1 }
            if ($LASTEXITCODE -eq 0) {
                Write-Info "SHA256SUMS is attested by $attestRepo's release workflow"
                # Only releases from 3.0 are attested, and every one names its release (RELEASE_TAG,
                # listed in SHA256SUMS): an older release's files cannot pass for a newer tag.
                $wantTag = $null
                foreach ($line in (Get-Content -Path $sumsPath)) {
                    $fields = $line.Trim() -split '\s+'
                    if ($fields.Count -ge 2 -and $fields[1].TrimStart('*') -eq 'RELEASE_TAG') { $wantTag = $fields[0].ToLowerInvariant() }
                }
                $tagPath = Join-Path $Tmp 'RELEASE_TAG'
                $haveTag = $false
                if ($wantTag) { try { Get-Asset -Name 'RELEASE_TAG' -Destination $tagPath; $haveTag = $true } catch { $haveTag = $false } }
                if (-not $haveTag) {
                    $attestProblem = 'the attested SHA256SUMS names no release (no RELEASE_TAG), which every release from 3.0 has'
                } elseif ((Get-FileHash -Algorithm SHA256 -LiteralPath $tagPath).Hash.ToLowerInvariant() -ne $wantTag) {
                    $attestProblem = 'RELEASE_TAG does not match its checksum'
                } else {
                    $named = (Get-Content -Raw -LiteralPath $tagPath).Trim()
                    if ("$rtag" -and $named -ne "$rtag") {
                        $attestProblem = "release $rtag carries the attested files of release ${named}: an older release's files under a newer name are how a fixed problem comes back"
                    } elseif (-not "$rtag") {
                        Write-Info "the attested files are release $named"
                    }
                }
            } else {
                $lastLine = "$(@($aout) | Select-Object -Last 1)" -replace '[\x00-\x1f\x7f]', ''
                if ($lastLine.Length -gt 300) { $lastLine = $lastLine.Substring(0, 300) }
                $attestProblem = "the attestation of SHA256SUMS could not be confirmed: $lastLine"
            }
        }
        if ($attestProblem) {
            if ($SkipVerify) {
                Write-Host "! $attestProblem; continuing because of -SkipVerify."
            } else {
                Fail @"
$attestProblem.

  The files may not be the ones this project's release workflow published, or gh could not reach
  Sigstore to check. Nothing has been installed. If you are sure about where you got it,
  -SkipVerify installs anyway (checksums are still enforced).
"@
            }
        }
    }

    $sums = @{}
    foreach ($line in (Get-Content -Path $sumsPath)) {
        $fields = $line.Trim() -split '\s+'
        if ($fields.Count -lt 2) { continue }
        $sums[$fields[1].TrimStart('*')] = $fields[0].ToLowerInvariant()
    }

    foreach ($bin in $BinaryNames) {
        $asset = "${bin}_windows_${Arch}.exe"
        if (-not $sums.ContainsKey($asset)) {
            Fail "SHA256SUMS has no entry for $asset; refusing to install an unverified binary."
        }
        $want = $sums[$asset]
        $got = (Get-FileHash -Path $downloaded[$bin] -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($want -ne $got) {
            Fail @"
checksum mismatch for $asset.

    expected: $want
    actual:   $got

  The download was corrupted or tampered with. Nothing has been installed.
"@
        }
        Write-Info "verified $asset"
    }

    # -----------------------------------------------------------------------
    # Install — %LOCALAPPDATA% is per-user and needs no elevation.
    # -----------------------------------------------------------------------
    New-Item -ItemType Directory -Path $InstallLocation -Force | Out-Null
    $InstallLocation = (Resolve-Path -LiteralPath $InstallLocation).Path

    Write-Step "Installing to $InstallLocation"
    foreach ($bin in $BinaryNames) {
        $dest = Join-Path $InstallLocation "$bin.exe"
        Move-Item -LiteralPath $downloaded[$bin] -Destination $dest -Force
        Write-Info "installed $dest"
    }

    # -----------------------------------------------------------------------
    # Licence and third-party notices, covered by the same signed checksums.
    # (They are also inside the binary: maple-harness licenses.)
    # -----------------------------------------------------------------------
    $shareDir = Join-Path $InstallLocation 'licenses'
    foreach ($n in @('LICENSE', 'THIRD_PARTY_NOTICES.md')) {
        $np = Join-Path $Tmp $n
        try { Get-Asset -Name $n -Destination $np } catch { continue }
        if ($sums.ContainsKey($n) -and $sums[$n] -eq (Get-FileHash -Path $np -Algorithm SHA256).Hash.ToLowerInvariant()) {
            New-Item -ItemType Directory -Path $shareDir -Force | Out-Null
            Copy-Item -LiteralPath $np -Destination (Join-Path $shareDir $n) -Force
        } else {
            Write-Info "skipping ${n}: it is not covered by the signed checksums."
        }
    }
    if (Test-Path -LiteralPath $shareDir) { Write-Info "licences: $shareDir" }

    # -----------------------------------------------------------------------
    # Report
    # -----------------------------------------------------------------------
    Write-Host ''
    Write-Host 'Installed'
    foreach ($bin in $BinaryNames) {
        $dest = Join-Path $InstallLocation "$bin.exe"
        $reported = 'installed'
        try {
            $out = Invoke-Native { & $dest version 2>$null }
            if ($out) { $reported = ($out | Select-Object -First 1) }
        } catch {
            # A binary that will not run is still installed; `version` is a
            # courtesy, not a gate.
        }
        Write-Host ('  {0,-26} {1}' -f $bin, $reported)
    }

    # -----------------------------------------------------------------------
    # PATH — the user PATH is edited, never the machine PATH.
    # -----------------------------------------------------------------------
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $userPath) { $userPath = '' }
    $entries = $userPath -split ';' | Where-Object { $_ -ne '' }
    $onPath = $entries | Where-Object { $_.TrimEnd('\') -ieq $InstallLocation.TrimEnd('\') }

    if ($onPath) {
        Write-Host ''
        Write-Info "$InstallLocation is already on your user PATH"
    } else {
        Write-Host ''
        Write-Host "$InstallLocation is not on your PATH."
        $answer = 'n'
        if ([Environment]::UserInteractive) {
            $answer = Read-Host 'Add it to your user PATH now? [Y/n]'
            if ([string]::IsNullOrWhiteSpace($answer)) { $answer = 'y' }
        }
        if ($answer -match '^[Yy]') {
            $updated = if ($userPath) { "$userPath;$InstallLocation" } else { $InstallLocation }
            [Environment]::SetEnvironmentVariable('Path', $updated, 'User')
            $env:Path = "$env:Path;$InstallLocation"
            Write-Info 'added to your user PATH (open a new terminal for it to take effect)'
        } else {
            Write-Host ''
            Write-Host '  Add it yourself with:'
            Write-Host ''
            Write-Host ("    [Environment]::SetEnvironmentVariable('Path', " +
                "[Environment]::GetEnvironmentVariable('Path','User') + ';$InstallLocation', 'User')")
            Write-Host ''
            Write-Host '  or through Settings > System > About > Advanced system settings >'
            Write-Host '  Environment Variables > Path.'
        }
    }

    Write-Host ''
    Write-Host 'Run maple-harness to get started.'
    Write-Host 'Update later with:  maple-harness update'
    Write-Host ''
} finally {
    Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}

#!/usr/bin/env bash
#
# Install the MapleHarness binaries from GitHub Releases.
#
#   curl -fsSL https://raw.githubusercontent.com/kinncj/maple-harness-dist/main/install.sh | bash
#
#   ... | bash -s -- --install-location ~/.local/bin
#
# Release-based install needs a published repository with releases. If
# there is none yet, build from source instead: `make build` or
# `make dist/app` (see docs/install.md).
#
# No credential is needed for a public release repository, which is what
# the default is. A private one — or one with no release yet — answers 404
# to an anonymous request, which is indistinguishable from "no such
# release"; when a download fails and there is no credential, the error
# says so and names the two ways forward.
#
# An authenticated `gh` is used when present (it resolves release assets by
# name); GITHUB_TOKEN or GH_TOKEN is the alternative, parsed with python3
# rather than by hand, since a release payload's nested "uploader" object
# has URL templates containing braces that a sed-based parser can silently
# choke on.
#
# Every release is signed. The installer checks SHA256SUMS against the
# project's release key (built into this script, and into the binaries)
# before it trusts a single hash in it, and refuses a signature that does not
# match. It uses OpenSSL 3 for that; without it (a stock Mac, OpenSSL 1.1), the
# perl the system ships, or an already installed maple-harness; with none of
# them it goes on with the checksums and says so (MAPLEHARNESS_REQUIRE_SIGNATURE
# refuses instead). See https://kinncj.github.io/maple-harness/docs/install.html.
#
# Environment overrides:
#   MAPLEHARNESS_VERSION   release tag to install (default: latest)
#   MAPLEHARNESS_BIN_DIR   install directory (default: /usr/local/bin)
#   MAPLEHARNESS_REPO      release owner/repo (default: kinncj/maple-harness-dist)
#   GITHUB_TOKEN           optional (or GH_TOKEN, or an authenticated `gh`): only for a private fork
#
# Windows: use scripts/install.ps1.
#
set -euo pipefail

REPO="${MAPLEHARNESS_REPO:-kinncj/maple-harness-dist}"
VERSION="${MAPLEHARNESS_VERSION:-latest}"
BINARIES=("maple-proxy" "maple-harness")

# The keys releases are signed with, "name=<ed25519 base64>:<ml-dsa-65 base64>",
# comma separated. Must match common/pkg/selfupdate/keys.go (a test enforces it).
RELEASE_KEYS="${MAPLEHARNESS_RELEASE_KEYS:-current=1XGlJ101khS7yQlsN+s16TlDKd5qSIiiwPATvDiMW9k=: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}"

# Releases API base and public-download base. Overridable for one reason
# only: this script's own tests drive both paths against a local stub, and
# no test in this repository is allowed to touch the network. Test-only —
# deliberately absent from --help.
API="${MAPLEHARNESS_API:-https://api.github.com}"
PUBLIC_BASE="${MAPLEHARNESS_PUBLIC_BASE:-https://github.com}"

# --------------------------------------------------------------------------
# Output
# --------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; RED=''; GREEN=''; RESET=''
fi

info() { printf '  %s\n' "$*"; }
step() { printf '%s→%s %s\n' "$BOLD" "$RESET" "$*"; }
err()  { printf '\n%serror:%s %s\n' "$RED" "$RESET" "$1" >&2; exit "${2:-1}"; }
need() { command -v "$1" >/dev/null 2>&1 || err "'$1' is required but was not found on PATH."; }

usage() {
  cat <<EOF
Install the MapleHarness binaries.

  --install-location DIR   where to put the binaries (default: /usr/local/bin)
  --no-herdr               skip the herdr integration entirely
  --quiet                  suppress the logo
  --skip-verify            install a release that is not signed, or whose attestation
                           fails (the checksums are still enforced). Not recommended.
  -h, --help               this message

Environment:
  MAPLEHARNESS_VERSION   release tag (default: latest)
  MAPLEHARNESS_BIN_DIR   install directory
  MAPLEHARNESS_REPO      owner/repo to install from
  GITHUB_TOKEN           optional (avoids rate limits, or needed for a private fork)
  MAPLEHARNESS_REQUIRE_SIGNATURE  set to refuse a release whose signature this machine cannot
                         check whatever the options say, and a release from before signing
  MAPLEHARNESS_RELEASE_KEYS  trusted release keys (name=base64 public key, comma
                         separated) instead of the ones built into this script
EOF
}

# --------------------------------------------------------------------------
# Banner — same ANSI Shadow mark as the README logo and the TUI splash
# --------------------------------------------------------------------------
banner() {
  [ -n "${QUIET:-}" ] && return 0
  local c="" r=""
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then c=$'\033[38;5;202m'; r=$'\033[0m'; fi
  printf '%s\n' "${c}"
  cat <<'LOGO'
███╗   ███╗ █████╗ ██████╗ ██╗     ███████╗
████╗ ████║██╔══██╗██╔══██╗██║     ██╔════╝
██╔████╔██║███████║██████╔╝██║     █████╗  
██║╚██╔╝██║██╔══██║██╔═══╝ ██║     ██╔══╝  
██║ ╚═╝ ██║██║  ██║██║     ███████╗███████╗
╚═╝     ╚═╝╚═╝  ╚═╝╚═╝     ╚══════╝╚══════╝
            H A R N E S S
LOGO
  printf '%s\n' "${r}"
}

# --------------------------------------------------------------------------
# Arguments
# --------------------------------------------------------------------------
INSTALL_LOCATION=""
# The harness reports to herdr under its own name and needs nothing
# installed for it — see install_herdr_shim. --no-herdr is kept so the
# detection can be skipped entirely.
NO_HERDR=""
QUIET=""
SKIP_VERIFY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --install-location) INSTALL_LOCATION="${2:-}"; shift 2 ;;
    --install-location=*) INSTALL_LOCATION="${1#*=}"; shift ;;
    --no-herdr) NO_HERDR=1; shift ;;
    --quiet) QUIET=1; shift ;;
    --skip-verify) SKIP_VERIFY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) err "unknown option: $1" ;;
  esac
done

banner

need curl
need uname

# --------------------------------------------------------------------------
# Platform
# --------------------------------------------------------------------------
os=$(uname -s | tr '[:upper:]' '[:lower:]')
case "$os" in
  linux|darwin) ;;
  *) err "unsupported OS: $os (Windows users: use scripts/install.ps1)" ;;
esac

arch=$(uname -m)
case "$arch" in
  x86_64|amd64) arch=amd64 ;;
  arm64|aarch64) arch=arm64 ;;
  *) err "unsupported architecture: $arch" ;;
esac

# The sidecar runs Apple's on-device models, which need Apple silicon: releases build it for darwin/arm64
# only, so an Intel Mac installs the harness and proxy without it.
if [ "$os" = "darwin" ] && [ "$arch" = "arm64" ]; then
  BINARIES+=("maple-sidecar")
fi

# --------------------------------------------------------------------------
# Auth — optional
# --------------------------------------------------------------------------
# An authenticated gh, or a token, is used when present and never demanded:
# the default repository is public. What a missing credential costs is
# explained where it matters — at the failed download — because GitHub
# answers 404 for a private repository and for a release that does not
# exist alike, and the two need different answers.
USE_GH=""
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  USE_GH=1
fi
: "${GITHUB_TOKEN:=${GH_TOKEN:-}}"

# no_credential_hint is appended to a failed download when nothing was
# signed in, since that is the one case where 404 is ambiguous.
no_credential_hint() {
  if [ -z "$USE_GH" ] && [ -z "${GITHUB_TOKEN:-}" ]; then
    printf '%s' "

  GitHub answers 404 both for a release that does not exist and for a
  private repository you cannot see. If ${REPO} is private, sign in with
  'gh auth login' or set GITHUB_TOKEN and run this again. If no release has
  been published yet, build from source instead: make build (or make dist/app)."
  fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# fetch <asset-name> <dest> — download one release asset; fails if it is
# absent. Falls back to an unauthenticated request when neither gh nor
# GITHUB_TOKEN is available, which is the normal case for a public repo.
fetch() {
  if [ -n "$USE_GH" ]; then
    if [ "$VERSION" = "latest" ]; then
      gh release download --repo "$REPO" --pattern "$1" --output "$2" --clobber 2>/dev/null && return 0
    else
      gh release download "$VERSION" --repo "$REPO" --pattern "$1" --output "$2" --clobber 2>/dev/null && return 0
    fi
  fi

  if [ "$VERSION" = "latest" ]; then
    dl_url="${PUBLIC_BASE}/${REPO}/releases/latest/download/$1"
  else
    dl_url="${PUBLIC_BASE}/${REPO}/releases/download/${VERSION}/$1"
  fi
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL -H "Authorization: Bearer ${GITHUB_TOKEN}" -o "$2" "$dl_url" 2>/dev/null && return 0
  else
    curl -fsSL -o "$2" "$dl_url" 2>/dev/null && return 0
  fi

  # Private-repo fallback: browser_download_url 404s without a session, so
  # the asset id + API endpoint is the only path that honors a token.
  [ -n "${GITHUB_TOKEN:-}" ] || return 1
  need python3
  rel_url="${API}/repos/${REPO}/releases/latest"
  [ "$VERSION" = "latest" ] || rel_url="${API}/repos/${REPO}/releases/tags/${VERSION}"
  id=$(curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
         -H "Accept: application/vnd.github+json" "$rel_url" \
       | python3 -c "import json,sys; rel=json.load(sys.stdin); m=[a['id'] for a in rel['assets'] if a['name']=='$1']; print(m[0] if m else '')")
  [ -n "$id" ] || return 1
  curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
    -H "Accept: application/octet-stream" \
    -o "$2" "${API}/repos/${REPO}/releases/assets/${id}"
}

# GitHub's "latest release" never includes pre-releases, so until there is a stable release
# it answers 404. In that case install the newest release of any kind, and say so.
NOTE=""
resolve_latest() {
  [ "$VERSION" = "latest" ] || return 0
  # The web page /releases/latest redirects to the list of releases when there is no stable one
  # (and answers 200), so ask the API, which answers 404.
  local listing tag
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL -H "Authorization: Bearer ${GITHUB_TOKEN}" -H "Accept: application/vnd.github+json" \
      -o /dev/null "${API}/repos/${REPO}/releases/latest" 2>/dev/null && return 0
    listing=$(curl -fsSL -H "Authorization: Bearer ${GITHUB_TOKEN}" -H "Accept: application/vnd.github+json" \
      "${API}/repos/${REPO}/releases?per_page=1" 2>/dev/null) || return 0
  else
    curl -fsSL -H "Accept: application/vnd.github+json" -o /dev/null "${API}/repos/${REPO}/releases/latest" 2>/dev/null && return 0
    listing=$(curl -fsSL -H "Accept: application/vnd.github+json" \
      "${API}/repos/${REPO}/releases?per_page=1" 2>/dev/null) || return 0
  fi
  tag=$(printf '%s' "$listing" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1)
  if [ -n "$tag" ]; then
    VERSION="$tag"
    NOTE="there is no stable release yet, so this installs the newest pre-release, ${tag}"
  fi
}
resolve_latest

printf '\n%sMapleHarness%s\n' "$BOLD" "$RESET"
printf '%s%s %s (%s/%s)%s\n\n' "$DIM" "$REPO" "$VERSION" "$os" "$arch" "$RESET"
[ -z "$NOTE" ] || info "$NOTE"

# --------------------------------------------------------------------------
# Download
# --------------------------------------------------------------------------
for bin in "${BINARIES[@]}"; do
  asset="${bin}_${os}_${arch}"
  step "Downloading ${asset}"
  fetch "$asset" "${tmp}/${asset}" \
    || err "no asset named ${asset} in release ${VERSION} of ${REPO}.

  Either the release predates this installer's binary names, or the release is
  still publishing. List what it does have:

    gh release view ${VERSION} --repo ${REPO}$(no_credential_hint)"
done

# --------------------------------------------------------------------------
# Where things go (needed by verification, which may use an installed copy)
# --------------------------------------------------------------------------
if [ -n "$INSTALL_LOCATION" ]; then
  bindir="$INSTALL_LOCATION"
else
  bindir="${MAPLEHARNESS_BIN_DIR:-/usr/local/bin}"
fi
case "$bindir" in "~"/*) bindir="${HOME}/${bindir#"~"/}" ;; esac

# --------------------------------------------------------------------------
# Verify the signature on SHA256SUMS
# --------------------------------------------------------------------------
# Checksums only prove the download matches the checksum file, and an
# attacker who can replace the binary can replace that file too. The
# signature is what ties the file to the project.
#
# The signed message is  "maple-harness-release-v1\n" + tag + "\n" + the
# exact bytes of SHA256SUMS, so a signature cannot be moved to another
# release or another file.

# openssl_candidates sets OPENSSL_CANDS: MAPLEHARNESS_OPENSSL alone when it is set (it chooses the
# OpenSSL, so a typo is refused rather than quietly replaced), otherwise the one on PATH, then Homebrew's.
openssl_candidates() {
  if [ -n "${MAPLEHARNESS_OPENSSL:-}" ]; then
    OPENSSL_CANDS=("$MAPLEHARNESS_OPENSSL")
  else
    OPENSSL_CANDS=(openssl /opt/homebrew/opt/openssl/bin/openssl /usr/local/opt/openssl/bin/openssl)
  fi
}

# openssl_ed25519 prints the openssl that can verify Ed25519 with raw input,
# or nothing. macOS ships LibreSSL, which cannot; Homebrew's OpenSSL can.
openssl_ed25519() {
  local cand
  openssl_candidates
  for cand in "${OPENSSL_CANDS[@]}"; do
    command -v "$cand" >/dev/null 2>&1 || continue
    # Prove it, rather than trusting a version string: sign and verify.
    local d; d=$(mktemp -d) || continue
    if "$cand" genpkey -algorithm ed25519 -out "$d/k.pem" >/dev/null 2>&1 \
       && printf x > "$d/m" \
       && "$cand" pkeyutl -sign -inkey "$d/k.pem" -rawin -in "$d/m" -out "$d/s" >/dev/null 2>&1 \
       && "$cand" pkeyutl -verify -inkey "$d/k.pem" -rawin -in "$d/m" -sigfile "$d/s" >/dev/null 2>&1; then
      rm -rf "$d"; printf '%s' "$cand"; return 0
    fi
    rm -rf "$d"
  done
  return 1
}

# openssl_mldsa prints the openssl that can verify ML-DSA-65 (OpenSSL 3.5 or
# newer), or nothing. Proven by signing and verifying, as above.
openssl_mldsa() {
  local cand
  openssl_candidates
  for cand in "${OPENSSL_CANDS[@]}"; do
    command -v "$cand" >/dev/null 2>&1 || continue
    local d; d=$(mktemp -d) || continue
    if "$cand" genpkey -algorithm ML-DSA-65 -out "$d/k.pem" >/dev/null 2>&1 \
       && printf x > "$d/m" \
       && "$cand" pkeyutl -sign -inkey "$d/k.pem" -rawin -in "$d/m" -pkeyopt context-string:t -out "$d/s" >/dev/null 2>&1 \
       && "$cand" pkeyutl -verify -inkey "$d/k.pem" -rawin -in "$d/m" -pkeyopt context-string:t -sigfile "$d/s" >/dev/null 2>&1; then
      rm -rf "$d"; printf '%s' "$cand"; return 0
    fi
    rm -rf "$d"
  done
  return 1
}

# ed25519_pl prints a small perl program that verifies an Ed25519 signature (RFC 8032, 5.1.7) with the
# two modules every perl carries (Math::BigInt, Digest::SHA): for a machine with no OpenSSL 3, which is
# every stock Mac (its LibreSSL has no Ed25519; its /usr/bin/perl does the arithmetic). It only ever
# verifies, with the public key built into this script; there is no secret in it. Arguments: the files of
# the 32-byte public key, the 64-byte signature and the message. It prints one line and exits 0 only when
# the signature is that key's over that message; S below the group order and both points decoded as the
# RFC says, the equation checked without the cofactor (as OpenSSL does).
ed25519_pl() {
  cat <<'PERL_ED25519'
# Ed25519 verification (RFC 8032, section 5.1.7) with the modules every perl carries: exit 0 and one line of
# output only when the 64-byte signature in file 2 is the 32-byte public key in file 1's over file 3.
use strict; use warnings;
BEGIN { @INC = grep { !ref($_) && $_ ne '.' } @INC }
use Math::BigInt try => 'GMP,Pari';
use Digest::SHA qw(sha512);
sub slurp { open(my $h, '<:raw', $_[0]) or exit 2; local $/; my $b = <$h>; close $h; defined $b ? $b : '' }
exit 2 unless @ARGV == 3;
my ($pub, $sig, $msg) = map { slurp($_) } @ARGV;
exit 1 unless length($pub) == 32 && length($sig) == 64;
my $p = Math::BigInt->new(2)->bpow(255)->bsub(19);
my $L = Math::BigInt->new(2)->bpow(252)->badd(Math::BigInt->new('27742317777372353535851937790883648493'));
sub mul { $_[0]->copy->bmul($_[1])->bmod($p) }
sub add { $_[0]->copy->badd($_[1])->bmod($p) }
sub sub_ { $_[0]->copy->bsub($_[1])->bmod($p) }
sub pw { $_[0]->copy->bmodpow($_[1], $p) }
sub num { Math::BigInt->new('0x' . unpack('H*', scalar reverse $_[0])) }
my $one = Math::BigInt->new(1);
my $d = mul(Math::BigInt->new(-121665)->bmod($p), pw(Math::BigInt->new(121666), $p->copy->bsub(2)));
my $d2 = add($d, $d);
my $sqrtm1 = pw(Math::BigInt->new(2), scalar $p->copy->bsub(1)->bdiv(4));
# A point is [X, Y, Z, T] with x = X/Z, y = Y/Z, xy = T/Z.
sub padd {
  my ($P, $Q) = @_;
  my $A = mul(sub_($P->[1], $P->[0]), sub_($Q->[1], $Q->[0]));
  my $B = mul(add($P->[1], $P->[0]), add($Q->[1], $Q->[0]));
  my $C = mul(mul($P->[3], $d2), $Q->[3]);
  my $D = mul(add($P->[2], $P->[2]), $Q->[2]);
  my ($E, $F, $G, $H) = (sub_($B, $A), sub_($D, $C), add($D, $C), add($B, $A));
  [mul($E, $F), mul($G, $H), mul($F, $G), mul($E, $H)]
}
sub smul {
  my ($k, $P) = @_;
  my $R = [Math::BigInt->new(0), $one->copy, $one->copy, Math::BigInt->new(0)];
  for my $bit (split //, substr($k->as_bin, 2)) {
    $R = padd($R, $R);
    $R = padd($R, $P) if $bit eq '1';
  }
  $R
}
sub decode {
  my $s = shift;
  my $y = num($s);
  my $sign = $y->copy->brsft(255)->is_odd ? 1 : 0;
  $y = $y->copy->bmod(Math::BigInt->new(2)->bpow(255));
  return undef if $y->bcmp($p) >= 0;
  my $y2 = mul($y, $y);
  my ($u, $v) = (sub_($y2, $one), add(mul($d, $y2), $one));
  my $v3 = mul(mul($v, $v), $v);
  my $x = mul(mul($u, $v3), pw(mul($u, mul(mul($v3, $v3), $v)), scalar $p->copy->bsub(5)->bdiv(8)));
  my $vx2 = mul($v, mul($x, $x));
  if ($vx2->bcmp($u) == 0) { }
  elsif ($vx2->bcmp(sub_(Math::BigInt->new(0), $u)) == 0) { $x = mul($x, $sqrtm1) }
  else { return undef }
  return undef if $x->is_zero && $sign;
  $x = sub_(Math::BigInt->new(0), $x) if ($x->is_odd ? 1 : 0) != $sign;
  [$x, $y, $one->copy, mul($x, $y)]
}
my $Bp = [Math::BigInt->new('15112221349535400772501151409588531511454012693041857206046113283949847762202'),
          Math::BigInt->new('46316835694926478169428394003475163141307993866256225615783033603165251855960'), $one->copy];
$Bp->[3] = mul($Bp->[0], $Bp->[1]);
my $Rs = substr($sig, 0, 32);
my $S = num(substr($sig, 32, 32));
exit 1 unless $S->bcmp($L) < 0;
my $A = decode($pub) or exit 1;
my $R = decode($Rs) or exit 1;
my $h = num(sha512($Rs . $pub . $msg))->bmod($L);
my ($lhs, $rhs) = (smul($S, $Bp), padd($R, smul($h, $A)));
exit 1 unless mul($lhs->[0], $rhs->[2])->bcmp(mul($rhs->[0], $lhs->[2])) == 0
           && mul($lhs->[1], $rhs->[2])->bcmp(mul($rhs->[1], $lhs->[2])) == 0;
print "maple-ed25519-verified\n";
exit 0;
PERL_ED25519
}

# perl_run <perl> <program> <pub> <sig> <msg>: 0 only when the program said the signature is good. Run
# from the private folder the program is in, with no PERL5LIB or PERL5OPT (the program also drops "."
# from where modules are looked for, which perls before 5.26 had).
perl_run() {
  local out
  out=$(cd "$(dirname "$2")" && PERL5LIB="" PERL5OPT="" "$1" "$2" "$3" "$4" "$5" 2>/dev/null) || return 1
  [ "$out" = "maple-ed25519-verified" ]
}

# perl_ed25519 prints the perl that can verify Ed25519 with the program above, or nothing. Proven, as
# for OpenSSL, rather than trusted: it must accept a known signature (RFC 8032, test 2) and refuse the
# same signature over another message. The system's own /usr/bin/perl comes before one found on PATH.
# MAPLEHARNESS_PERL chooses the program (this script's tests), by its full path only: a bare name
# would be looked for on PATH, and is not used.
perl_ed25519() {
  local cand d
  if [ -n "${MAPLEHARNESS_PERL:-}" ]; then
    case "$MAPLEHARNESS_PERL" in /*) ;; *) return 1 ;; esac
    # One program, its name taken as it is written (spaces, and a * or ? that is not a pattern).
    set -- "$MAPLEHARNESS_PERL"
  else
    set -- /usr/bin/perl perl
  fi
  d=$(mktemp -d)
  ed25519_pl > "$d/v.pl"
  printf '\x3d\x40\x17\xc3\xe8\x43\x89\x5a\x92\xb7\x0a\xa7\x4d\x1b\x7e\xbc\x9c\x98\x2c\xcf\x2e\xc4\x96\x8c\xc0\xcd\x55\xf1\x2a\xf4\x66\x0c' > "$d/pub"
  printf '\x92\xa0\x09\xa9\xf0\xd4\xca\xb8\x72\x0e\x82\x0b\x5f\x64\x25\x40\xa2\xb2\x7b\x54\x16\x50\x3f\x8f\xb3\x76\x22\x23\xeb\xdb\x69\xda\x08\x5a\xc1\xe4\x3e\x15\x99\x6e\x45\x8f\x36\x13\xd0\xf1\x1d\x8c\x38\x7b\x2e\xae\xb4\x30\x2a\xee\xb0\x0d\x29\x16\x12\xbb\x0c\x00' > "$d/sig"
  printf '\x72' > "$d/msg"; printf '\x73' > "$d/other"
  for cand in "$@"; do
    command -v "$cand" >/dev/null 2>&1 || continue
    if perl_run "$cand" "$d/v.pl" "$d/pub" "$d/sig" "$d/msg" && ! perl_run "$cand" "$d/v.pl" "$d/pub" "$d/sig" "$d/other"; then
      rm -rf "$d"; printf '%s' "$cand"; return 0
    fi
  done
  rm -rf "$d"
  return 1
}

# b64d — decode base64 from stdin. GNU and busybox take -d; older macOS releases documented only
# -D (or --decode). Reads its input once, so a failed first try can be retried.
b64d() {
  local in; in=$(cat)
  printf '%s' "$in" | base64 -d 2>/dev/null || printf '%s' "$in" | base64 -D 2>/dev/null
}

# key_id <base64 public key> — first 8 bytes of its SHA-256, in hex: the id a
# signature file carries.
key_id() {
  local d; d=$(mktemp -d)
  printf '%s' "$1" | b64d > "$d/raw" 2>/dev/null || { rm -rf "$d"; return 1; }
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$d/raw" | cut -c1-16
  else shasum -a 256 "$d/raw" | cut -c1-16; fi
  rm -rf "$d"
}

sig_field() { awk -F': *' -v k="$2" '$1 == k { print $2; exit }' "$1" | tr -d '\r'; }

# installed_verdict <SHA256SUMS> <sigfile> <tag> <hybrid: 1 or empty> — what a maple-harness that was
# installed before this download says about the signature, with its own keys (both halves from 4.0).
#   0  it checked the signature, and it is good
#   1  it checked the signature, and it is not: final, whatever else on this machine could check
#   2  it gave no verdict: none is installed, it cannot be run, it says it does not carry this key
#      (exit 4, from 4.1.3), or it is from before 4.0 and the file is a hybrid one, which it cannot
#      read and answers with the same "no" as a bad signature
# Anything else from it is a "no": a version that cannot be read is not taken for an old one.
installed_verdict() {
  local h="${bindir}/maple-harness" rc ver major
  [ -x "$h" ] || return 2
  "$h" update --verify-release "$1" --sig "$2" --version "$3" >/dev/null 2>&1 && rc=0 || rc=$?
  # 3 (a kind of file it does not know) is no verdict only from a maple-harness older than 4.0, below: the
  # installer reads v1 and v2 files alone, and every one from 4.0 reads both, so a 4.x that says it cannot
  # read this file is saying no (security review 348.8).
  case "$rc" in 0) return 0 ;; 4|126|127) return 2 ;; esac
  if [ -n "$4" ]; then
    ver=$("$h" version 2>/dev/null | head -n1 | tr -d '\r') || ver=""
    # "maple-harness 3.9.2 (...)" or "v3.9.2": the first number that is followed by a dot.
    major=$(printf '%s\n' "$ver" | sed -n 's/^[^0-9]*\([0-9][0-9]*\)\.[0-9].*$/\1/p')
    case "$major" in ''|*[!0-9]*) ;; *) [ "${#major}" -le 4 ] && [ "$major" -lt 4 ] && return 2 ;; esac
  fi
  return 1
}

# verify_signature <SHA256SUMS> <sigfile> — sets SIGNED_BY and SIGNED_TAG, or
# exits with an explanation.
verify_signature() {
  local sums="$1" sigf="$2" header keyid tag sigb64 pqb64 line name pub pq id ossl d found="" ids
  local hv rejected="the installed maple-harness rejected the signature on SHA256SUMS. Nothing has been installed."
  # MAPLEHARNESS_OPENSSL naming no program is a typo: refused before anything else is tried.
  if [ -n "${MAPLEHARNESS_OPENSSL:-}" ] && ! command -v "$MAPLEHARNESS_OPENSSL" >/dev/null 2>&1; then return 4; fi
  # Read as the programs' own parser reads it, byte for byte: printable ASCII and line ends only (a
  # carriage return only right before a line end). A file that means one thing here and another to
  # an installed maple-harness once let half of the signature go unchecked (security review 348.8).
  if [ -n "$(LC_ALL=C tr -d '\n -~' < "$sigf" | LC_ALL=C tr -d '\r' | LC_ALL=C tr '\000-\377' 'x')" ] \
    || [ -n "$(LC_ALL=C tr '\r' '\001' < "$sigf" | LC_ALL=C awk '{ n = length($0); for (i = 1; i < n; i++) if (substr($0, i, 1) == "\001") { print "x"; exit } }')" ] \
    || [ "$(LC_ALL=C tail -c 1 "$sigf" | LC_ALL=C tr '\r' 'x')" = "x" ]; then
    err "the release signature holds bytes that do not belong in one. Nothing has been installed."
  fi
  header=$(head -n1 "$sigf" | tr -d '\r')
  case "$header" in
    "maple-harness-release-signature v1"|"maple-harness-release-signature v2") ;;
    *) err "the release signature has an unexpected header. Nothing has been installed." ;;
  esac
  # Each field once, nothing unknown: as strict as the programs' own parser.
  if tail -n +2 "$sigf" | tr -d '\r' | awk -F': *' 'NF { if (seen[$1]++ || ($1 != "key" && $1 != "tag" && $1 != "sig" && $1 != "mldsa65")) bad = 1 } END { exit !bad }'; then
    err "the release signature has a repeated or unknown field. Nothing has been installed."
  fi
  pqb64=$(sig_field "$sigf" mldsa65)
  case "$header" in
    *v2) [ -n "$pqb64" ] || err "the hybrid release signature has no ML-DSA part. Nothing has been installed." ;;
    *) [ -z "$pqb64" ] || err "the release signature is malformed (an ML-DSA part in a v1 file). Nothing has been installed." ;;
  esac
  keyid=$(sig_field "$sigf" key); tag=$(sig_field "$sigf" tag); sigb64=$(sig_field "$sigf" sig)

  [ -n "$keyid" ] && [ -n "$tag" ] && [ -n "$sigb64" ] || err "the release signature is incomplete. Nothing has been installed."
  # Nothing from the file reaches the terminal or a command before it has a strict shape.
  # Lengths by ${#...} and characters by case patterns, in the C locale: no regex repeat counts,
  # which BSD (macOS) and busybox grep cap at 255.
  local LC_ALL=C
  [ "${#keyid}" -eq 16 ] && case "$keyid" in *[!0-9a-f]*) false ;; esac \
    || err "the release signature names no valid key id. Nothing has been installed."
  # The key line exactly: those 16 characters and nothing after them (a colon after them was cut away by the
  # field reader above and kept by the programs' parser).
  tr -d '\r' < "$sigf" | grep -qxF "key: $keyid" \
    || err "the release signature names no valid key id. Nothing has been installed."
  [ "${#tag}" -ge 1 ] && [ "${#tag}" -le 65 ] && case "$tag" in *[!0-9A-Za-z.+-]*|[.+-]*|v[.+-]*) false ;; esac \
    || err "the release signature names no valid release. Nothing has been installed."
  # Ed25519: 64 bytes (86 base64 characters and "=="); ML-DSA-65: 3309 bytes (4412, no padding).
  [ "${#sigb64}" -eq 88 ] && case "${sigb64%==}" in *[!A-Za-z0-9+/]*) false ;; esac && [ "${sigb64%==}" != "$sigb64" ] \
    || err "the Ed25519 signature has the wrong shape. Nothing has been installed."
  if [ -n "$pqb64" ]; then
    [ "${#pqb64}" -eq 4412 ] && case "$pqb64" in *[!A-Za-z0-9+/]*) false ;; esac \
      || err "the ML-DSA-65 signature has the wrong shape. Nothing has been installed."
  fi
  if [ "$VERSION" != "latest" ] && [ "$tag" != "$VERSION" ]; then
    err "the signature is for release ${tag}, not ${VERSION}: it was moved from another release. Nothing has been installed."
  fi

  # Which trusted key made it? Each key once: one listed twice (once without its ML-DSA half) is refused.
  ids=" "
  while IFS= read -r line; do
    line=$(printf '%s' "$line" | tr -d ' \r'); [ -n "$line" ] || continue
    case "$line" in *=*) name="${line%%=*}"; pub="${line#*=}" ;; *) name="key"; pub="$line" ;; esac
    # A hybrid key is "<Ed25519 base64>:<ML-DSA-65 base64>" (":" is not in base64).
    pq=""; case "$pub" in *:*) pq="${pub#*:}"; pub="${pub%%:*}" ;; esac
    id=$(key_id "$pub") || continue
    case "$ids" in *" $id "*) err "release key ${id} is listed twice in the trusted keys: give each key once, with both halves. Nothing has been installed." ;; esac
    ids="${ids}${id} "
    if [ "$id" = "$keyid" ] && [ -z "$found" ]; then found=1; SIGNED_BY="$name"; SIGNED_PUB="$pub"; SIGNED_PQ="$pq"; fi
  done <<KEYS
$(printf '%s' "$RELEASE_KEYS" | tr ',' '\n')
KEYS
  if [ -z "$found" ]; then
    case "$RELEASE_KEYS" in *PLACEHOLDER-not-a-release-key*)
      err "this installer has no release key yet (it carries a placeholder), so it cannot verify anything.

  This is a build of the installer that predates the project's first signed
  release. Get the installer from the release you are installing, or see
  https://kinncj.github.io/maple-harness/docs/install.html. Nothing has been installed." ;;
    esac
    err "this release is signed by key ${keyid}, which this installer does not trust.

  If the project rotated its key, get a newer installer. If you did not expect
  this, do not install: the download may have been tampered with.
  Nothing has been installed."
  fi
  SIGNED_TAG="$tag"
  # A hybrid key is satisfied only by a hybrid signature: an Ed25519 one alone is refused.
  if [ -n "$SIGNED_PQ" ] && [ -z "$pqb64" ]; then
    err "this release carries only an Ed25519 signature, but its key is hybrid (Ed25519 and ML-DSA-65): both are needed.

  Nothing has been installed. Do not use these files."
  fi

  d=$(mktemp -d)
  printf 'maple-harness-release-v1\n%s\n' "$tag" > "$d/msg"; cat "$sums" >> "$d/msg"
  printf '%s' "$sigb64" | b64d > "$d/sig" 2>/dev/null || err "the signature is not valid base64. Nothing has been installed."

  if ossl=$(openssl_ed25519); then
    # An Ed25519 public key in DER is a fixed 12-byte prefix and the 32 raw bytes.
    { printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; printf '%s' "$SIGNED_PUB" | b64d; } > "$d/pub.der"
    { echo '-----BEGIN PUBLIC KEY-----'; base64 < "$d/pub.der" | tr -d '\n' | fold -w 64; echo; echo '-----END PUBLIC KEY-----'; } > "$d/pub.pem"
    if "$ossl" pkeyutl -verify -pubin -inkey "$d/pub.pem" -rawin -in "$d/msg" -sigfile "$d/sig" >/dev/null 2>&1; then
      if [ -z "$SIGNED_PQ" ]; then rm -rf "$d"; return 0; fi
      # The ML-DSA-65 half, where this OpenSSL can (3.5 or newer). The same message, context "maple-harness-release".
      if ossl=$(openssl_mldsa); then
        # An ML-DSA-65 public key in DER is a fixed 22-byte prefix and the 1952 raw bytes.
        { printf '\x30\x82\x07\xb2\x30\x0b\x06\x09\x60\x86\x48\x01\x65\x03\x04\x03\x12\x03\x82\x07\xa1\x00'; printf '%s' "$SIGNED_PQ" | b64d; } > "$d/pq.der"
        { echo '-----BEGIN PUBLIC KEY-----'; base64 < "$d/pq.der" | tr -d '\n' | fold -w 64; echo; echo '-----END PUBLIC KEY-----'; } > "$d/pq.pem"
        printf '%s' "$pqb64" | b64d > "$d/pqsig" 2>/dev/null || err "the ML-DSA signature is not valid base64. Nothing has been installed."
        if "$ossl" pkeyutl -verify -pubin -inkey "$d/pq.pem" -rawin -in "$d/msg" -pkeyopt context-string:maple-harness-release -sigfile "$d/pqsig" >/dev/null 2>&1; then
          rm -rf "$d"; SIGNED_HOW=" (Ed25519 + ML-DSA-65)"; return 0
        fi
        rm -rf "$d"
        err "the ML-DSA-65 signature on SHA256SUMS does NOT match. The release was altered after it was signed, or is not genuine.

  Nothing has been installed. Do not use these files."
      fi
      # This OpenSSL cannot check ML-DSA-65. An installed maple-harness from 4.0 can (its own keys,
      # both halves), and its "no" stops everything; one from before cannot read the hybrid file.
      rm -rf "$d"
      installed_verdict "$sums" "$sigf" "$tag" 1 && hv=0 || hv=$?
      if [ "$hv" -eq 0 ]; then SIGNED_HOW=" (Ed25519 + ML-DSA-65, the second via the installed maple-harness)"; return 0; fi
      if [ "$hv" -eq 1 ]; then err "$rejected"; fi
      if [ -n "${MAPLEHARNESS_REQUIRE_MLDSA:-}" ]; then
        err "the release's ML-DSA-65 signature cannot be checked here (OpenSSL 3.5 or newer is needed), and MAPLEHARNESS_REQUIRE_MLDSA is set.

  Nothing has been installed. Install OpenSSL 3.5 or newer and run this again."
      fi
      SIGNED_HOW=" (Ed25519; this OpenSSL cannot check the ML-DSA-65 half, 3.5 or newer can)"; return 0
    fi
    rm -rf "$d"
    err "the signature on SHA256SUMS does NOT match. The release was altered after it was signed, or is not genuine.

  Nothing has been installed. Do not use these files."
  fi

  # No usable OpenSSL (a stock Mac, an older Linux). An installed maple-harness carries the same keys
  # and checks both halves, so it is asked first — but only one that was installed before this
  # download: the downloaded binary cannot vouch for itself. Its "no" stops everything.
  installed_verdict "$sums" "$sigf" "$tag" "$pqb64" && hv=0 || hv=$?
  if [ "$hv" -eq 0 ]; then rm -rf "$d"; SIGNED_BY="${SIGNED_BY} (via the installed maple-harness)"; return 0; fi
  if [ "$hv" -eq 1 ]; then rm -rf "$d"; err "$rejected"; fi

  # None that can answer. perl checks the Ed25519 signature with the program above, and stands where
  # an OpenSSL too old for ML-DSA-65 stands: a signature that does not match stops everything.
  # Not with a MAPLEHARNESS_OPENSSL that names no program (a typo: refused above, as before).
  local pl=""
  pl=$(perl_ed25519) || pl=""
  if [ -n "$pl" ]; then
    printf '%s' "$SIGNED_PUB" | b64d > "$d/pub.raw" 2>/dev/null || err "the release key is not valid base64. Nothing has been installed."
    ed25519_pl > "$d/v.pl"
    if ! perl_run "$pl" "$d/v.pl" "$d/pub.raw" "$d/sig" "$d/msg"; then
      rm -rf "$d"
      err "the signature on SHA256SUMS does NOT match. The release was altered after it was signed, or is not genuine.

  Nothing has been installed. Do not use these files."
    fi
    rm -rf "$d"
    if [ -z "$SIGNED_PQ" ]; then SIGNED_HOW=" (Ed25519, checked with perl)"; return 0; fi
    if [ -n "${MAPLEHARNESS_REQUIRE_MLDSA:-}" ]; then
      err "the release's ML-DSA-65 signature cannot be checked here (OpenSSL 3.5 or newer is needed), and MAPLEHARNESS_REQUIRE_MLDSA is set.

  Nothing has been installed. Install OpenSSL 3.5 or newer and run this again."
    fi
    SIGNED_HOW=" (Ed25519, checked with perl; the ML-DSA-65 half needs OpenSSL 3.5 or newer)"; return 0
  fi
  rm -rf "$d"
  # Nothing here could check it: 2 where no OpenSSL 3 is present (OpenSSL 1.1, LibreSSL) and no perl could;
  # 3 where an OpenSSL 3 or later failed the probe (FIPS mode without Ed25519, a broken OPENSSL_CONF, a
  # full temp folder), said as such; 4 where MAPLEHARNESS_OPENSSL names no program (a typo: refused).
  local cand
  if [ -n "${MAPLEHARNESS_OPENSSL:-}" ] && ! command -v "$MAPLEHARNESS_OPENSSL" >/dev/null 2>&1; then return 4; fi
  openssl_candidates
  for cand in "${OPENSSL_CANDS[@]}"; do
    command -v "$cand" >/dev/null 2>&1 || continue
    # OpenSSL 3 or later (not LibreSSL, OpenSSL 1.x or BoringSSL's "OpenSSL 1.1.1 (compatible...)").
    case "$("$cand" version 2>/dev/null)" in "OpenSSL "[3-9]*|"OpenSSL "[1-9][0-9]*) return 3 ;; esac
  done
  return 2
}

SIGNED_BY=""; SIGNED_TAG=""; SIGNED_PUB=""; SIGNED_PQ=""; SIGNED_HOW=""; SIGNATURE_UNCHECKED=""

# Releases published before releases were signed, as "tag sha256-of-their-SHA256SUMS". An unsigned
# release installs only if its SHA256SUMS is exactly one of these (and is that tag, when one is asked
# for); every later release must carry a signature. The same list is in install.ps1 (a test checks).
# scripts/pre-signing-releases.sh prints it from the published releases. "latest" takes only
# PRE_SIGNING_LATEST, the last stable release before signing (what "latest" was until a signed one):
# never an older one, so "latest" cannot be rolled back to a release with problems since fixed.
PRE_SIGNING_LATEST="v3.3.6"
PRE_SIGNING_RELEASES="
v4.0.0-rc3 ce88764b50dd506704e419232b02726ac1120f9ff04d0f64ddd721409069045f
v4.0.0-rc2 23fef6956b3dac3130a106398773d6cbcbcc708c74c5e86c27dcafe48523703f
v4.0.0-rc1 a8ac0310aa3d68531899652d021076bdb82a20c978972bd009b51b9fcfba94e1
v3.3.6 56d32c8a5fa3077b7e0f6cc0533b03952e57586f71d21a5c3d08466432718bb6
v3.3.5 96dba1828501bc07ccaba8c15e77552e99787dc98b5470b8389af359a15905fe
v3.3.4 50cf36dbf34aea3fd2580e0581aa96d39f9913edfc050b88f0678e3c02013ebf
v3.3.3 8b6a78d70515b9590cbffdcdb7832ed5739d9e49c7f54df87c377513f2da051e
v3.3.2 ac31ad3ef3e9653a3c2263a83e4027b01b96401569c25f98689392c526892706
v3.3.1 a40f5333f30eae8d937c3076f0764ff249af2087cb93036078cea9131b1340ee
v3.3.0 d0a5fc713848395673f00d740cd97a88eacaed3664ab66a63712972017419763
v3.2.0 1107eddb391fd85c1a770d15b3ccb3bdb303f2a08f64409c72641d0f31d10a61
v3.1.0 db2c7bc233f27d21cdb2cd326f5c211fcc7b8690b409ca94ab88cbb7e1d34923
v3.0.2 dbb08afc0f2fd4c393e42f32ddc6a70ab88e61ea68c02465628a26305d7e4c95
v3.0.1 6f1aff98333423ddd89d2c2c895becfb625baee5afe930dd3300a7a6ce2f8b39
v3.0.0 95b7aa22fbad2a2a3ddf4bbea48b2ef61d45015d5b763c2110f88cb96cf4959c
v2.6.3 4a33401905b146f8130b6ae23bccf8f7ce5b95f209609f13c4722e6b1ab37382
v2.6.2 ae85939871c9f008fbbb2c190d7718956b4803b7eccb8e1375dd36531d563afa
v2.6.1 fc5d3323a96da94d815cea555540aabfbf8d6f459950cbbdc3670ee74ccb47b3
v2.6.0 47b466898da4058a0278caaa3d736e379eddeab7d9c5220c65813585877cf325
v2.5.0 9994d2c9ec49ed54b8fa301ede435e139d353f2964b4d671a2d145a6941bc679
v2.4.0 5ef4229f4ecbea4c48b6ed401beb518eef9071219ab1d0d825721d936183d479
v2.3.1 f03a9c8fca92807c98ce0c34faafb49225f26fb5cefdf4b1f6ee3ae0d5ed32b1
v2.3.0 d96a43f96acaed359500be0a13a03449cdc34e65ec8a8449eece7336bcd51150
v2.2.3 efc29961944bc3f84ff4a43d2f120bbaaf400e172414941297f69899a2a64400
v2.2.2 e561636bdfd7de026242a0074463268cdcb3bd8cbab9519e59b8331c7b4c80f6
v2.2.1 6c7943393bc541b8d8b7f52c88d80ffe33a42c995538e69df3f4b77f4427ebd6
v2.2.0 522dffe8d57e9c25eabc6a6380a07581ee8475f872fecff71f524903fb07bd46
v2.1.2 f65ee7f7c2973e574388cee6a15688aad03e86398842035ff479f143ee745f7d
v2.1.1 32a64b4056853258487b4d6871aab66c200f6180a31e6b5678a0cefac4406e8d
v2.1.0 2417287bede974ebb68fd187066ba6e62ae5d2285b9173cdf91e6f910424a476
v2.0.1 d41db55f156408783cc1088da496804011d49165699e06a5cae858c0ade21258
v2.0.0 f646e646603b221f8d2bddc654c31d5f1db33a25c9457af062e7e1bd5c42e564
"
# pre_signing_release <SHA256SUMS> — prints the tag when the file is one of those releases.
pre_signing_release() {
  local h line t
  if command -v sha256sum >/dev/null 2>&1; then h=$(sha256sum "$1" | awk '{print $1}'); else h=$(shasum -a 256 "$1" | awk '{print $1}'); fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    t="${line%% *}"
    [ "${line#* }" = "$h" ] || continue
    if [ "$VERSION" = "$t" ] || { [ "$VERSION" = "latest" ] && [ "$t" = "$PRE_SIGNING_LATEST" ]; }; then printf '%s' "$t"; return 0; fi
  done <<LIST
$PRE_SIGNING_RELEASES
LIST
  return 1
}
if ! fetch "SHA256SUMS" "${tmp}/SHA256SUMS" 2>/dev/null; then
  err "this release publishes no SHA256SUMS; refusing to install unverified binaries."
fi
step "Verifying the release signature"
# The hybrid (Ed25519 + ML-DSA-65) signature first; SHA256SUMS.sig is the older, Ed25519-only one.
sigfile=""
if fetch "SHA256SUMS.hybrid.sig" "${tmp}/SHA256SUMS.hybrid.sig" 2>/dev/null; then sigfile="${tmp}/SHA256SUMS.hybrid.sig"
elif fetch "SHA256SUMS.sig" "${tmp}/SHA256SUMS.sig" 2>/dev/null; then sigfile="${tmp}/SHA256SUMS.sig"; fi
if [ -n "$sigfile" ]; then
  verify_signature "${tmp}/SHA256SUMS" "$sigfile" && vrc=0 || vrc=$?
  # The tag and signer come from the file: they count only once the signature checked out.
  [ "$vrc" -eq 0 ] || { SIGNED_TAG=""; SIGNED_BY=""; }
  if [ "$vrc" -eq 0 ]; then
    info "${GREEN}✓${RESET} SHA256SUMS is signed by ${SIGNED_BY} for ${SIGNED_TAG}${SIGNED_HOW}"
  elif [ -n "$SKIP_VERIFY" ]; then
    SIGNATURE_UNCHECKED=1
    printf '%s!%s %s\n' "$RED" "$RESET" "the release signature was not checked; continuing because of --skip-verify. The checksums still apply, but nothing proves they came from the project."
  elif [ "$vrc" -eq 4 ]; then
    err "MAPLEHARNESS_OPENSSL names no program (${MAPLEHARNESS_OPENSSL}). Fix it or unset it, then run this again.
  Nothing has been installed."
  elif [ "$vrc" -ne 2 ] && [ "$vrc" -ne 3 ]; then
    err "the release signature could not be checked. Nothing has been installed."
  else
    # Nothing here can check it: no OpenSSL 3 (or one that fails a test signature: FIPS mode without
    # Ed25519, a broken OPENSSL_CONF), no perl with Math::BigInt and Digest::SHA, no maple-harness
    # installed before. Everyone must be able to install (owner, 2026-12-10 and 2026-12-30): it goes on
    # with the checksums, as every release before signing did, and says so. A signature that is
    # checked and fails still stops everything above, as does an installed maple-harness's "no"; the
    # attestation is still required where gh can check it; once installed, every update checks it.
    why="this machine has no OpenSSL 3"
    [ "$vrc" -eq 3 ] && why="the OpenSSL 3 here failed a test signature (FIPS mode without Ed25519, OPENSSL_CONF, or a full temporary folder)"
    [ -z "${MAPLEHARNESS_REQUIRE_SIGNATURE:-}" ] || err "cannot check the release signature: ${why}, no perl that can do it
  (perl with Math::BigInt and Digest::SHA, which macOS and most Linux systems ship), no maple-harness
  is installed yet to do it, and MAPLEHARNESS_REQUIRE_SIGNATURE is set.

  Install OpenSSL 3 or perl (brew install openssl; apt, dnf, apk, pacman or zypper install openssl or perl)
  and run this again.
  Nothing has been installed."
    SIGNATURE_UNCHECKED=1
    printf '%s!%s %s\n' "$RED" "$RESET" "the release signature could not be checked on this machine (${why}, and no perl that can do it); going on with its checksums. They prove the download is whole, not that it came from the project."
    info "Every update from now on checks the signature itself. To check it here too: install OpenSSL 3 or perl (brew install openssl; apt, dnf, apk, pacman or zypper install openssl or perl)."
  fi
else
  if [ -z "$SKIP_VERIFY" ] && [ -z "${MAPLEHARNESS_RELEASE_KEYS:-}" ] && case "$RELEASE_KEYS" in *PLACEHOLDER-not-a-release-key*) true ;; *) false ;; esac; then
    # No release key is embedded: this project does not sign, and the
    # checksums below are what is verified. (With a key embedded, an
    # unsigned release is refused, so stripping a signature does nothing.)
    info "this release is not signed; verifying its checksums only"
  elif [ -n "$SKIP_VERIFY" ]; then
    printf '%s!%s %s\n' "$RED" "$RESET" "this release has no signature (SHA256SUMS.hybrid.sig); continuing because of --skip-verify. Nothing proves it came from the project."
  elif [ -z "${MAPLEHARNESS_REQUIRE_SIGNATURE:-}" ] && pre=$(pre_signing_release "${tmp}/SHA256SUMS"); then
    # Published before releases were signed: its exact SHA256SUMS is built into this installer, which
    # ties it to the project as a signature would. Anything else unsigned is refused below.
    info "${GREEN}✓${RESET} ${pre} is from before releases were signed; its SHA256SUMS is the one this installer knows"
  else
    err "this release is not signed (no SHA256SUMS.hybrid.sig), so its authenticity cannot be checked.

  Nothing has been installed. If you are sure about where you got it,
  --skip-verify installs anyway (checksums are still enforced)."
  fi
fi

# Where SHA256SUMS comes from: the published repository's own release workflow attests it while the
# release is a draft (SHA256SUMS.attestation.json, signed through GitHub, logged publicly by
# Sigstore). With GitHub's gh 2.67 or newer installed, it is checked against that exact workflow on
# main, no sign-in needed. From 3.0 every release has one, so for those (and for "latest") a missing
# attestation is refused when gh can check it; an older release has none. Only for the published
# repository: the check names its workflow.
ATTEST_REPO="kinncj/maple-harness-dist"
ATTEST_ID="https://github.com/${ATTEST_REPO}/.github/workflows/attest.yml@refs/heads/main"
gh_attests() {  # gh is there, knows attestations, and is 2.67.0 or newer (older ones could pass nothing)
  command -v gh >/dev/null 2>&1 && gh attestation --help >/dev/null 2>&1 || return 1
  ghv=$(gh --version 2>/dev/null | sed -n 's/^gh version \([0-9][0-9]*\)\.\([0-9][0-9]*\)\..*/\1 \2/p' | head -n1)
  [ -n "$ghv" ] || return 1
  set -- $ghv
  [ "$1" -gt 2 ] || { [ "$1" -eq 2 ] && [ "$2" -ge 67 ]; }
}
attest_expected() {  # every release from 3.0 has one: decided by the release's own tag, never by the word "latest"
  rtag="$SIGNED_TAG"                       # checked by the signature above, when there is one
  [ -n "$rtag" ] || { [ "$VERSION" != latest ] && rtag="$VERSION"; }
  if [ -z "$rtag" ]; then                  # "latest": the tag GitHub says it is
    rtag=$(curl -fsSL -H "Accept: application/vnd.github+json" "${API}/repos/${REPO}/releases/latest" 2>/dev/null \
      | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1) || rtag=""   # pipefail: a curl error is "not known"
  fi
  # A signature that could not be checked vouches for nothing (not even its tag), so its release must be
  # attested: every signed release is 4.0 or later, and has one.
  [ -z "$SIGNATURE_UNCHECKED" ] || return 0
  [ -n "$rtag" ] || return 1               # not known (GitHub not answering): a rate limit must not stop installs
  # Fails closed: only a tag that reads as a version below 3 is spared ("v9-x" or "V9.0.0" is not).
  case "$rtag" in
    v[0-9]*|[0-9]*) major=${rtag#v}; major=${major%%[!0-9]*}; [ -n "$major" ] && [ "$major" -lt 3 ] && return 1 ;;
  esac
  return 0
}
# check_release_tag: the attested SHA256SUMS lists RELEASE_TAG, the file matches, and it names the release.
check_release_tag() {
  want=$(awk '$2 == "RELEASE_TAG" || $2 == "*RELEASE_TAG" { print $1; exit }' "${tmp}/SHA256SUMS")
  [ -n "$want" ] && fetch "RELEASE_TAG" "${tmp}/RELEASE_TAG" 2>/dev/null \
    || { attest_fail "the attested SHA256SUMS names no release (no RELEASE_TAG), which every release from 3.0 has"; return; }
  if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "${tmp}/RELEASE_TAG" | awk '{print $1}'); else got=$(shasum -a 256 "${tmp}/RELEASE_TAG" | awk '{print $1}'); fi
  [ "$got" = "$want" ] || { attest_fail "RELEASE_TAG does not match its checksum"; return; }
  named=$(tr -d '\r\n' < "${tmp}/RELEASE_TAG")
  # A signature that could not be checked: only a release from 4.0 (every signed one) is taken, whatever
  # GitHub's API says or does not say, so genuine older files cannot stand in (security review 259).
  if [ -n "$SIGNATURE_UNCHECKED" ]; then
    nmaj=${named#v}; nmaj=${nmaj%%[!0-9]*}
    if [ -z "$nmaj" ] || [ "$nmaj" -lt 4 ]; then
      attest_fail "the release signature could not be checked here, and the attested files are release ${named}: only a signed release (4.0 or later) is taken that way"; return
    fi
  fi
  if [ -n "$rtag" ] && [ "$named" != "$rtag" ]; then
    attest_fail "release ${rtag} carries the attested files of release ${named}: an older release's files under a newer name are how a fixed problem comes back"
  elif [ -z "$rtag" ]; then
    info "the attested files are release ${named}"
  fi
}
attest_fail() {
  if [ -n "$SKIP_VERIFY" ]; then
    printf '%s!%s %s\n' "$RED" "$RESET" "$1; continuing because of --skip-verify."
  else
    err "$1.

  The files may not be the ones this project's release workflow published, or gh could not reach
  Sigstore to check. Nothing has been installed. If you are sure about where you got it,
  --skip-verify installs anyway (checksums are still enforced)."
  fi
}
repo_norm=$(printf '%s' "$REPO" | tr '[:upper:]' '[:lower:]' | sed 's#^[[:space:]/]*##; s#[[:space:]/]*$##')
if [ "$repo_norm" = "$ATTEST_REPO" ]; then
  have_att=""
  fetch "SHA256SUMS.attestation.json" "${tmp}/SHA256SUMS.attestation.json" 2>/dev/null && [ -s "${tmp}/SHA256SUMS.attestation.json" ] && have_att=1
  if ! gh_attests; then
    [ -n "$have_att" ] && info "this release is attested; with GitHub's gh (2.67 or newer) installed, this installer checks that too"
  elif [ -z "$have_att" ]; then
    if attest_expected; then
      attest_fail "this release has no attestation of SHA256SUMS (SHA256SUMS.attestation.json), which every release from 3.0 has"
    else
      info "this release is from before attestations; its checksums and signature are what is checked"
    fi
  elif aout=$(gh attestation verify "${tmp}/SHA256SUMS" --repo "$ATTEST_REPO" \
       --bundle "${tmp}/SHA256SUMS.attestation.json" --cert-identity "$ATTEST_ID" \
       --source-ref refs/heads/main --deny-self-hosted-runners 2>&1); then
    info "${GREEN}✓${RESET} SHA256SUMS is attested by ${ATTEST_REPO}'s release workflow"
    # Only releases from 3.0 are attested, and every one names its release: always checked.
    rtag=""; attest_expected || true; check_release_tag   # an unknown tag is fine here (set -e)
  else
    attest_fail "the attestation of SHA256SUMS could not be confirmed: $(printf '%s' "$aout" | tail -n 1 | tr -cd '[:print:]' | cut -c1-300)"
  fi
fi

if command -v sha256sum >/dev/null 2>&1; then
  sha256_of() { sha256sum "$1" | awk '{print $1}'; }
else
  need shasum
  sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }
fi

for bin in "${BINARIES[@]}"; do
  asset="${bin}_${os}_${arch}"
  want=$(awk -v a="$asset" '$2 == a || $2 == "*"a { print $1; exit }' "${tmp}/SHA256SUMS")
  [ -n "$want" ] || err "SHA256SUMS has no entry for ${asset}; refusing to install an unverified binary."
  got=$(sha256_of "${tmp}/${asset}")
  [ "$want" = "$got" ] || err "checksum mismatch for ${asset}.

    expected: ${want}
    actual:   ${got}

  The download was corrupted or tampered with. Nothing has been installed."
  info "${GREEN}✓${RESET} verified ${asset}"
done

# --------------------------------------------------------------------------
# Install, elevating only when the target is not writable
# --------------------------------------------------------------------------
SUDO=""
if [ ! -d "$bindir" ]; then
  if ! mkdir -p "$bindir" 2>/dev/null; then
    command -v sudo >/dev/null 2>&1 || err "cannot create ${bindir} and sudo is unavailable (use --install-location)"
    SUDO="sudo"
    $SUDO mkdir -p "$bindir" || err "cannot create ${bindir} (use --install-location)"
  fi
fi
if [ -z "$SUDO" ] && [ ! -w "$bindir" ]; then
  command -v sudo >/dev/null 2>&1 || err "${bindir} is not writable and sudo is unavailable (use --install-location)"
  SUDO="sudo"
fi

step "Installing to ${bindir}"
for bin in "${BINARIES[@]}"; do
  asset="${bin}_${os}_${arch}"
  chmod +x "${tmp}/${asset}"
  $SUDO mv "${tmp}/${asset}" "${bindir}/${bin}" || err "failed to install ${bindir}/${bin}"
  info "installed ${bindir}/${bin}"
done

# --------------------------------------------------------------------------
# Short aliases
# --------------------------------------------------------------------------
# The full names are what releases, self-update and the docs use; these are
# for typing. Symlinks rather than copies so `mpl update` updates the one
# real binary, and a stale alias can't diverge from it.
link_alias() {
  alias_name="$1"
  target="$2"
  [ -x "${bindir}/${target}" ] || return 0
  if $SUDO ln -sf "${target}" "${bindir}/${alias_name}" 2>/dev/null; then
    info "linked ${bindir}/${alias_name} -> ${target}"
  else
    info "note: could not create the ${alias_name} alias in ${bindir}"
  fi
}
# The short names were once cch and ccp. Remove those old links, only when they point at ours.
for old in cch ccp; do
  if [ -L "${bindir}/${old}" ]; then
    case "$(readlink "${bindir}/${old}")" in maple-harness|maple-proxy) $SUDO rm -f "${bindir}/${old}" ;; esac
  fi
done
link_alias mpl maple-harness
link_alias mplp maple-proxy

# --------------------------------------------------------------------------
# Licence and third-party notices
# --------------------------------------------------------------------------
# The binaries contain other people's code, whose licences require their
# notices to travel with it. They are also inside the binary
# (`maple-harness licenses`); these are the readable copies, covered by the
# same signed checksums. A release that predates them just lacks them.
case "$(basename "$bindir")" in
  bin) sharedir="$(dirname "$bindir")/share/maple-harness" ;;
  *)   sharedir="${bindir}/maple-harness-licenses" ;;
esac
notice_files=()
for f in LICENSE THIRD_PARTY_NOTICES.md; do
  if fetch "$f" "${tmp}/$f" 2>/dev/null; then
    want=$(awk -v a="$f" '$2 == a || $2 == "*"a { print $1; exit }' "${tmp}/SHA256SUMS")
    if [ -z "$want" ] || [ "$want" != "$(sha256_of "${tmp}/$f")" ]; then
      printf '%s!%s %s\n' "$RED" "$RESET" "skipping ${f}: it is not covered by the signed checksums."
      continue
    fi
    notice_files+=("$f")
  fi
done
if [ "${#notice_files[@]}" -gt 0 ]; then
  if $SUDO mkdir -p "$sharedir" 2>/dev/null; then
    for f in "${notice_files[@]}"; do $SUDO cp "${tmp}/$f" "${sharedir}/$f" 2>/dev/null; done
    info "licences: ${sharedir}"
  else
    info "note: could not create ${sharedir}; the licences are also available with: maple-harness licenses"
  fi
fi

# herdr needs nothing installed.
#
# It used to need two things: `herdr integration install <id>`, and a
# symlink putting a borrowed agent name on PATH. The symlink existed
# because herdr's hook script only runs for an agent herdr launched
# itself, and launching means `herdr agent start --kind <k>` where the
# kind is the executable name herdr types into the pane.
#
# The harness reports to herdr directly now
# (app/harness/internal/herdr): it finds the socket at its fixed path,
# works out which pane it is in by walking its own process ancestry
# against `pane.process_info`, and calls `pane.report_agent` under its
# own name. Verified on herdr 0.9.0 — an unknown agent id is accepted
# for *reporting*, even though detection manifests reject one, which is
# the distinction the old advice missed.
#
# So there is no integration to install, no id to borrow, no shim on
# PATH, and nothing for this installer to do. Start the harness in a
# herdr pane however you like and the pane labels itself.
install_herdr_shim() {
  command -v herdr >/dev/null 2>&1 || return 0
  info "herdr: detected — the harness reports its state directly, nothing to install."
  return 0
}

[ -n "$NO_HERDR" ] || install_herdr_shim

# --------------------------------------------------------------------------
# Report
# --------------------------------------------------------------------------
printf '\n%sInstalled%s\n' "$BOLD" "$RESET"
for bin in "${BINARIES[@]}"; do
  if [ -x "${bindir}/${bin}" ]; then
    # The sidecar is a server: it ignores its arguments and never exits, so it is not asked for a version.
    case "$bin" in
      maple-sidecar) printf '  %-32s %s\n' "$bin" "installed" ;;
      *) printf '  %-32s %s\n' "$bin" "$("${bindir}/${bin}" version 2>/dev/null </dev/null | head -n1 || echo 'installed')" ;;
    esac
  fi
done

case ":${PATH}:" in
  *":${bindir}:"*)
    # shellcheck disable=SC2016  # backticks here are prose, not a subshell
    printf '\n%sRun `maple-harness` (or `mpl`) to get started.%s\n\n' "$DIM" "$RESET"
    ;;
  *)
    printf '\n%s!%s %s is not on your PATH. Add it:\n\n' "$RED" "$RESET" "$bindir"
    # shellcheck disable=SC2016  # $PATH must stay literal: this is advice to paste, not to run
    printf '    echo '\''export PATH="%s:$PATH"'\'' >> ~/.zshrc && exec zsh\n\n' "$bindir"
    ;;
esac

# Optional: the bash sandbox needs bubblewrap on Linux (macOS has its own).
optional_sandbox_hint() {
  [ "$(uname -s)" = "Linux" ] || return 0
  [ -n "${MAPLE_TEST_HAVE_BWRAP:-}" ] && return 0
  if [ -z "${MAPLE_TEST_OS_RELEASE:-}" ]; then
    command -v bwrap >/dev/null 2>&1 && return 0
  fi
  local rel="${MAPLE_TEST_OS_RELEASE:-/etc/os-release}" ids="" cmd
  [ -r "$rel" ] && ids="$(grep -E '^(ID|ID_LIKE)=' "$rel" | tr -d '"' | cut -d= -f2 | tr '\n' ' ')"
  case " $ids " in
    *" arch "*|*" manjaro "*)     cmd="sudo pacman -S bubblewrap" ;;
    *" debian "*|*" ubuntu "*)    cmd="sudo apt install bubblewrap" ;;
    *" fedora "*|*" rhel "*)      cmd="sudo dnf install bubblewrap" ;;
    *" opensuse "*|*" suse "*)    cmd="sudo zypper install bubblewrap" ;;
    *" alpine "*)                 cmd="sudo apk add bubblewrap" ;;
    *) cmd="" ;;
  esac
  printf '%sOptional:%s bubblewrap lets the harness contain bash commands (/sandbox).\n' "$BOLD" "$RESET"
  if [ -n "$cmd" ]; then
    printf '  %s\n\n' "$cmd"
  else
    printf '  Arch: sudo pacman -S bubblewrap | Debian/Ubuntu: sudo apt install bubblewrap | Fedora: sudo dnf install bubblewrap\n\n'
  fi
}
optional_sandbox_hint

printf '%sUpdate later with:  maple-harness update%s\n\n' "$DIM" "$RESET"

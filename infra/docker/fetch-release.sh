#!/usr/bin/env bash
#
# fetch-release.sh VERSION ARCH OUTDIR
#
# Downloads maple-proxy for linux/ARCH from a published release, and refuses it unless it is
# genuine: SHA256SUMS must carry its checksum, and when the release is signed (SHA256SUMS.hybrid.sig)
# the signature must verify against a trusted release key, exactly as the installer checks it.
# Used by the Dockerfile's build stage; it can be run by hand too.
#
# Environment:
#   MAPLE_REPO          owner/repo of the releases (default kinncj/maple-harness-dist)
#   MAPLE_RELEASE_KEYS  trusted keys, "name=<ed25519 b64>:<ml-dsa-65 b64>", comma separated
#                       (default: the keys built into the installer)
#   MAPLE_DOWNLOAD_BASE where releases are downloaded from (default https://github.com)
set -euo pipefail

VERSION="${1:?usage: fetch-release.sh VERSION ARCH OUTDIR}"
ARCH="${2:?usage: fetch-release.sh VERSION ARCH OUTDIR}"
OUT="${3:?usage: fetch-release.sh VERSION ARCH OUTDIR}"
REPO="${MAPLE_REPO:-kinncj/maple-harness-dist}"
BASE="${MAPLE_DOWNLOAD_BASE:-https://github.com}"
# Must match the installer's RELEASE_KEYS (a test checks it).
RELEASE_KEYS="${MAPLE_RELEASE_KEYS:-PLACEHOLDER-not-a-release-key=kdIYytfg0VNDBAGp4Lco4AjgX+p/7m/mdJsFcSjO5K0=}"

case "$VERSION" in v*) ;; *) VERSION="v${VERSION}" ;; esac
case "$ARCH" in amd64|arm64) ;; *) echo "fetch-release: unsupported architecture ${ARCH} (amd64 or arm64)" >&2; exit 1 ;; esac
asset="maple-proxy_linux_${ARCH}"

err() { printf 'fetch-release: %s\n' "$1" >&2; exit 1; }
fetch() { curl -fsSL --retry 3 -o "$2" "${BASE}/${REPO}/releases/download/${VERSION}/$1"; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fetch SHA256SUMS "$tmp/SHA256SUMS" || err "${VERSION} has no SHA256SUMS; refusing unverified binaries"

# MAPLE_SUMS_SHA256: the digest of SHA256SUMS as checked against the release's attestation (by the
# published image's workflow, or by you with gh attestation verify): any other file is refused.
if [ -n "${MAPLE_SUMS_SHA256:-}" ]; then
  [ "$(sha256sum "$tmp/SHA256SUMS" | awk '{print $1}')" = "$MAPLE_SUMS_SHA256" ] \
    || err "SHA256SUMS is not the attested one (MAPLE_SUMS_SHA256): the release was altered or is not genuine"
  echo "fetch-release: SHA256SUMS is the attested one"
fi

# From 3.0 SHA256SUMS lists RELEASE_TAG, naming its own release: an older SHA256SUMS cannot come
# back under another tag. A release from before has none.
want_tag=$(awk '$2 == "RELEASE_TAG" || $2 == "*RELEASE_TAG" { print $1; exit }' "$tmp/SHA256SUMS")
if [ -n "$want_tag" ]; then
  fetch RELEASE_TAG "$tmp/RELEASE_TAG" || err "${VERSION}'s SHA256SUMS lists RELEASE_TAG, which is missing"
  [ "$(sha256sum "$tmp/RELEASE_TAG" | awk '{print $1}')" = "$want_tag" ] || err "RELEASE_TAG does not match its checksum"
  [ "$(tr -d '\r\n' < "$tmp/RELEASE_TAG")" = "$VERSION" ] || err "SHA256SUMS names another release, not ${VERSION}"
elif [ -n "${MAPLE_SUMS_SHA256:-}" ]; then
  err "the attested SHA256SUMS names no release (no RELEASE_TAG), which every release from 3.0 has"
fi

# The signed message is "maple-harness-release-v1\n" + tag + "\n" + the exact bytes of SHA256SUMS.
# SHA256SUMS.hybrid.sig (since 4.0) carries an Ed25519 and an ML-DSA-65 signature of it; a key with an
# ML-DSA half ("<ed25519 b64>:<ml-dsa-65 b64>") needs both. This build is ours: no Ed25519-only fallback.
sigf=""
if fetch SHA256SUMS.hybrid.sig "$tmp/SHA256SUMS.hybrid.sig" 2>/dev/null; then sigf="$tmp/SHA256SUMS.hybrid.sig"
elif fetch SHA256SUMS.sig "$tmp/SHA256SUMS.sig" 2>/dev/null; then sigf="$tmp/SHA256SUMS.sig"; fi
if [ -n "$sigf" ]; then
  field() { awk -F': *' -v k="$1" '$1 == k { print $2; exit }' "$sigf" | tr -d '\r'; }
  # Each field once, nothing unknown: as strict as the programs' own parser.
  if tail -n +2 "$sigf" | tr -d '\r' | awk -F': *' 'NF { if (seen[$1]++ || ($1 != "key" && $1 != "tag" && $1 != "sig" && $1 != "mldsa65")) bad = 1 } END { exit !bad }'; then
    err "the release signature has a repeated or unknown field"
  fi
  header=$(head -n1 "$sigf" | tr -d '\r')
  keyid=$(field key); tag=$(field tag); sig=$(field sig); pqsig=$(field mldsa65)
  case "$header" in
    "maple-harness-release-signature v1") [ -z "$pqsig" ] || err "the release signature is malformed" ;;
    "maple-harness-release-signature v2") [ -n "$pqsig" ] || err "the hybrid release signature has no ML-DSA part" ;;
    *) err "the release signature has an unexpected header" ;;
  esac
  printf '%s' "$keyid" | grep -Eq '^[0-9a-f]{16}$' || err "the release signature names no valid key id"
  [ "$tag" = "$VERSION" ] || err "the signature is not for ${VERSION}"
  pub=""; pq=""; ids=""
  for entry in $(printf '%s' "$RELEASE_KEYS" | tr ',' ' '); do
    k="${entry#*=}"; kpq=""
    case "$k" in *:*) kpq="${k#*:}"; k="${k%%:*}" ;; esac
    id=$(printf '%s' "$k" | base64 -d | sha256sum | cut -c1-16)
    case " $ids " in *" $id "*) err "release key ${id} is listed twice" ;; esac
    ids="$ids $id"
    if [ "$id" = "$keyid" ]; then pub="$k"; pq="$kpq"; fi
  done
  [ -n "$pub" ] || err "${VERSION} is signed by key ${keyid}, which is not trusted here"
  [ -z "$pq" ] || [ -n "$pqsig" ] || err "${VERSION} carries only an Ed25519 signature, but its key is hybrid (Ed25519 and ML-DSA-65): both are needed"
  { printf 'maple-harness-release-v1\n%s\n' "$tag"; cat "$tmp/SHA256SUMS"; } > "$tmp/msg"
  printf '%s' "$sig" | base64 -d > "$tmp/sig"
  { printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; printf '%s' "$pub" | base64 -d; } > "$tmp/pub.der"
  openssl pkey -pubin -inform DER -in "$tmp/pub.der" -out "$tmp/pub.pem" 2>/dev/null || err "the release key does not read"
  openssl pkeyutl -verify -pubin -inkey "$tmp/pub.pem" -rawin -in "$tmp/msg" -sigfile "$tmp/sig" >/dev/null 2>&1 \
    || err "the signature on SHA256SUMS does NOT match: the release was altered or is not genuine"
  how="Ed25519"
  if [ -n "$pq" ]; then
    # An ML-DSA-65 public key in DER: a fixed 22-byte prefix and the 1952 raw bytes. OpenSSL 3.5 or newer.
    { printf '\x30\x82\x07\xb2\x30\x0b\x06\x09\x60\x86\x48\x01\x65\x03\x04\x03\x12\x03\x82\x07\xa1\x00'; printf '%s' "$pq" | base64 -d; } > "$tmp/pq.der"
    openssl pkey -pubin -inform DER -in "$tmp/pq.der" -out "$tmp/pq.pem" 2>/dev/null \
      || err "this OpenSSL cannot read an ML-DSA-65 key (3.5 or newer is needed to check the release)"
    printf '%s' "$pqsig" | base64 -d > "$tmp/pqsig" 2>/dev/null || err "the ML-DSA signature is not valid base64"
    openssl pkeyutl -verify -pubin -inkey "$tmp/pq.pem" -rawin -in "$tmp/msg" -pkeyopt context-string:maple-harness-release -sigfile "$tmp/pqsig" >/dev/null 2>&1 \
      || err "the ML-DSA-65 signature on SHA256SUMS does NOT match: the release was altered or is not genuine"
    how="Ed25519 + ML-DSA-65"
  fi
  echo "fetch-release: SHA256SUMS signed by key ${keyid} for ${tag} (${how})"
else
  case "$RELEASE_KEYS" in
    *PLACEHOLDER-not-a-release-key*) echo "fetch-release: ${VERSION} is not signed; checking its checksums only" ;;
    *) err "${VERSION} is not signed, and a release key is trusted: refusing it" ;;
  esac
fi

fetch "$asset" "$tmp/$asset" || err "${VERSION} has no ${asset}"
want=$(awk -v a="$asset" '$2 == a || $2 == "*"a { print $1; exit }' "$tmp/SHA256SUMS")
[ -n "$want" ] || err "SHA256SUMS has no entry for ${asset}"
got=$(sha256sum "$tmp/$asset" | awk '{print $1}')
[ "$want" = "$got" ] || err "checksum mismatch for ${asset} (expected ${want}, got ${got})"

mkdir -p "$OUT/licenses"
install -m 0555 "$tmp/$asset" "$OUT/maple-proxy"
for f in LICENSE THIRD_PARTY_NOTICES.md; do
  if fetch "$f" "$tmp/$f" 2>/dev/null; then
    w=$(awk -v a="$f" '$2 == a { print $1; exit }' "$tmp/SHA256SUMS")
    if [ -n "$w" ] && [ "$w" = "$(sha256sum "$tmp/$f" | awk '{print $1}')" ]; then cp "$tmp/$f" "$OUT/licenses/$f"; fi
  fi
done
echo "fetch-release: verified ${asset} ${VERSION}"

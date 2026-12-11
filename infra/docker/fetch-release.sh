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
RELEASE_KEYS="${MAPLE_RELEASE_KEYS:-current=1XGlJ101khS7yQlsN+s16TlDKd5qSIiiwPATvDiMW9k=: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}"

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

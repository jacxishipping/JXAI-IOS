#!/usr/bin/env bash
#
# Build a signed JXAI IOS IPA on run.cloud.
#
# Required environment:
#   RUN_CLOUD_API_KEY             run.cloud API key
#   SIGNING_P12_BASE64             base64 of your Apple Distribution .p12
#     or CERTIFICATE_P12           path to the .p12 file instead
#   SIGNING_P12_PASSWORD           password for the .p12 file
#   PROVISIONING_PROFILE_BASE64     base64 of the App Store .mobileprovision
#     or PROVISIONING_PROFILE       path to the .mobileprovision file instead
#
# Optional environment:
#   RUN_CLOUD_API_URL              defaults to https://api.run.cloud
#   CONFIGURATION                  Release (default) or Debug
#   OUTPUT                         build/JXAI-IOS.ipa (default)
#   APPLICATION_ID                 run.cloud application id for artifact reuse
#   BUILD_KEY                      idempotency key; defaults to the git SHA and run attempt

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROJECT="JXAI IOS.xcodeproj"
SCHEME="JXAI IOS"
SDK="iphoneos"
CONFIGURATION="${CONFIGURATION:-Release}"
OUTPUT="${OUTPUT:-build/JXAI-IOS.ipa}"

fail() {
    printf 'error: %s\n' "$1" >&2
    exit 1
}

decode_base64() {
    if base64 --decode </dev/null >/dev/null 2>&1; then
        base64 --decode
    else
        base64 -D
    fi
}

command -v runcloud >/dev/null 2>&1 || fail "runcloud CLI is not installed. Run: npm install -g runcloud"
[ -n "${RUN_CLOUD_API_KEY:-}" ] || fail "RUN_CLOUD_API_KEY is not set."
export RUN_CLOUD_API_URL="${RUN_CLOUD_API_URL:-https://api.run.cloud}"

[ -d "$PROJECT" ] || fail "Missing $PROJECT. Run this script from the JXAI IOS repository."

if [ -n "${RUNNER_TEMP:-}" ] && [ -d "${RUNNER_TEMP:-}" ]; then
    WORK_DIR="$(mktemp -d "$RUNNER_TEMP/jxai-runcloud.XXXXXX")"
else
    WORK_DIR="$(mktemp -d)"
fi
trap 'rm -rf "$WORK_DIR"' EXIT

if [ -n "${CERTIFICATE_P12:-}" ]; then
    CERT_P12="$CERTIFICATE_P12"
else
    [ -n "${SIGNING_P12_BASE64:-}" ] || fail "Set SIGNING_P12_BASE64 (base64 of the distribution .p12) or CERTIFICATE_P12."
    CERT_P12="$WORK_DIR/certificate.p12"
    printf '%s' "$SIGNING_P12_BASE64" | decode_base64 > "$CERT_P12" \
        || fail "SIGNING_P12_BASE64 is not valid base64."
fi
[ -s "$CERT_P12" ] || fail "Certificate file is missing or empty at $CERT_P12."
[ -n "${SIGNING_P12_PASSWORD:-}" ] || fail "SIGNING_P12_PASSWORD is not set."

if [ -n "${PROVISIONING_PROFILE:-}" ]; then
    PROFILE="$PROVISIONING_PROFILE"
else
    [ -n "${PROVISIONING_PROFILE_BASE64:-}" ] || fail "Set PROVISIONING_PROFILE_BASE64 (base64 of the .mobileprovision) or PROVISIONING_PROFILE."
    PROFILE="$WORK_DIR/profile.mobileprovision"
    printf '%s' "$PROVISIONING_PROFILE_BASE64" | decode_base64 > "$PROFILE" \
        || fail "PROVISIONING_PROFILE_BASE64 is not valid base64."
fi
[ -s "$PROFILE" ] || fail "Provisioning profile is missing or empty at $PROFILE."

mkdir -p "$(dirname "$OUTPUT")"

SOURCE_SHA="${GITHUB_SHA:-$(git rev-parse HEAD 2>/dev/null || echo local)}"
BUILD_KEY="${BUILD_KEY:-xcode-ipa-${SOURCE_SHA}-${GITHUB_RUN_ATTEMPT:-local}}"

ARGS=(
    xcode build .
    --project "$PROJECT"
    --scheme "$SCHEME"
    --sdk "$SDK"
    --configuration "$CONFIGURATION"
    --certificate-p12 "$CERT_P12"
    --certificate-password "$SIGNING_P12_PASSWORD"
    --provisioning-profile "$PROFILE"
    --idempotency-key "$BUILD_KEY"
    --output "$OUTPUT"
)
if [ -n "${APPLICATION_ID:-}" ]; then
    ARGS+=(--application-id "$APPLICATION_ID")
fi

runcloud "${ARGS[@]}"

[ -s "$OUTPUT" ] || fail "run.cloud finished without writing $OUTPUT."
printf 'IPA written to %s\n' "$OUTPUT"

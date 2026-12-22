#!/usr/bin/env bash
# Mac App Store submission pipeline for Verbinal.
#
# Prerequisites (done once):
#   1. Developer account enrolled, team A4ABW5VD88.
#   2. App ID created at developer.apple.com for com.codebg.Verbinal,
#      with the "Mac App Store" capability enabled.
#   3. That team's account signed into Xcode (Settings ▸ Accounts): signing is
#      automatic, and Xcode makes the certificates' provisioning profile.
#   4. Distribution certificates for the .app and the installer .pkg in the
#      login keychain (Xcode ▸ Settings ▸ Accounts ▸ Manage Certificates).
#   5. A valid App Store Connect listing for the bundle ID, with at minimum:
#        - App name, subtitle, description
#        - Category (Education)
#        - Screenshots at 1280×800 or 2880×1800
#        - Privacy Policy URL
#        - Support URL
#        - Privacy "Nutrition Label" answered in App Privacy
#   6. An App Store Connect API key, or an app-specific password for your Apple ID.
#
# Environment variables consumed by this script:
#   APPLE_ID_EMAIL     — Apple ID used for submission (if using --apple-id auth)
#   APP_PASSWORD       — app-specific password for that Apple ID (keychain reference
#                        via @keychain:ITEM works too, see `xcrun notarytool store-credentials`)
#   APP_STORE_KEY_ID   — App Store Connect API key id (preferred over apple-id)
#   APP_STORE_ISSUER   — App Store Connect issuer uuid
#   APP_STORE_KEY_PATH — path to the .p8 private key file (not needed when it is
#                        already AuthKey_<id>.p8 in ~/.appstoreconnect/private_keys)
#
# Usage:
#   scripts/mas-submit.sh                 # build + validate only (no upload)
#   UPLOAD=1 scripts/mas-submit.sh        # build + validate + upload to App Store Connect

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

BUILD_DIR="$REPO_ROOT/build"
ARCHIVE_PATH="$BUILD_DIR/Verbinal.xcarchive"
EXPORT_PATH="$BUILD_DIR/mas"

log() { printf '[mas-submit] %s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$1" >&2; exit 4; }

# ------------------------------------------------------------------
# 0. Credentials, checked before the long build.
# ------------------------------------------------------------------
auth_args=()
if [[ -n "${APP_STORE_KEY_ID:-}" ]]; then
    [[ -n "${APP_STORE_ISSUER:-}" ]] || fail "APP_STORE_KEY_ID is set: set APP_STORE_ISSUER too"
    KEY_FILE="AuthKey_${APP_STORE_KEY_ID}.p8"
    if [[ -n "${APP_STORE_KEY_PATH:-}" ]]; then
        [[ -f "$APP_STORE_KEY_PATH" && -r "$APP_STORE_KEY_PATH" ]] || fail "cannot read APP_STORE_KEY_PATH"
        # altool looks for the key by name, in a folder.
        KEY_DIR="$(mktemp -d)"
        trap 'rm -rf "$KEY_DIR"' EXIT
        ln -s "$(cd "$(dirname "$APP_STORE_KEY_PATH")" && pwd)/$(basename "$APP_STORE_KEY_PATH")" "$KEY_DIR/$KEY_FILE"
        export API_PRIVATE_KEYS_DIR="$KEY_DIR"
    elif [[ ! -f "${API_PRIVATE_KEYS_DIR:-$HOME/.appstoreconnect/private_keys}/$KEY_FILE" \
            && ! -f "$HOME/.private_keys/$KEY_FILE" && ! -f "$HOME/private_keys/$KEY_FILE" \
            && ! -f "$REPO_ROOT/private_keys/$KEY_FILE" ]]; then
        fail "set APP_STORE_KEY_PATH: $KEY_FILE is in none of altool's folders"
    fi
    auth_args=(--apiKey "$APP_STORE_KEY_ID" --apiIssuer "$APP_STORE_ISSUER")
elif [[ -n "${APPLE_ID_EMAIL:-}" ]]; then
    [[ -n "${APP_PASSWORD:-}" ]] || fail "APPLE_ID_EMAIL is set: set APP_PASSWORD too"
    # altool reads the secret itself, so it is never on a command line.
    case "$APP_PASSWORD" in
        @keychain:*|@env:*) password_ref="$APP_PASSWORD" ;;
        *) export APP_PASSWORD; password_ref="@env:APP_PASSWORD" ;;
    esac
    auth_args=(--username "$APPLE_ID_EMAIL" --password "$password_ref")
else
    fail "set APP_STORE_KEY_ID+APP_STORE_ISSUER+APP_STORE_KEY_PATH or APPLE_ID_EMAIL+APP_PASSWORD"
fi

# ------------------------------------------------------------------
# 1. Regenerate project (picks up any project.yml changes).
# ------------------------------------------------------------------
log "regenerating Xcode project"
xcodegen generate >/dev/null

# ------------------------------------------------------------------
# 2. Archive.
# ------------------------------------------------------------------
log "archiving (Release config)"
rm -rf "$ARCHIVE_PATH"
# A formatter when there is one; a failed archive stops the script either way.
formatter=(cat)
if command -v xcbeautify >/dev/null; then
    formatter=(xcbeautify --renderer terminal)
fi
xcodebuild \
    -project Verbinal.xcodeproj \
    -scheme Verbinal \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE_PATH" \
    -allowProvisioningUpdates \
    archive \
    | "${formatter[@]}"

if [[ ! -d "$ARCHIVE_PATH" ]]; then
    echo "ERROR: archive not produced at $ARCHIVE_PATH" >&2
    exit 2
fi

# ------------------------------------------------------------------
# 3. Export signed .pkg for Mac App Store.
# ------------------------------------------------------------------
log "exporting signed .pkg"
rm -rf "$EXPORT_PATH"
xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist "$REPO_ROOT/scripts/mas-export-options.plist" \
    -allowProvisioningUpdates

PKG_PATH=""
for pkg in "$EXPORT_PATH"/*.pkg; do
    if [[ -f "$pkg" ]]; then PKG_PATH="$pkg"; break; fi
done
if [[ -z "$PKG_PATH" ]]; then
    echo "ERROR: no .pkg produced in $EXPORT_PATH" >&2
    exit 3
fi
log "signed package: $PKG_PATH"

# ------------------------------------------------------------------
# 4. Validate (always) and optionally upload.
# ------------------------------------------------------------------
validate_args=(--type macos --file "$PKG_PATH" "${auth_args[@]}")

log "validating with App Store Connect"
xcrun altool --validate-app "${validate_args[@]}"
log "validation passed"

if [[ "${UPLOAD:-0}" == "1" ]]; then
    log "uploading to App Store Connect"
    xcrun altool --upload-app "${validate_args[@]}"
    log "upload complete — check App Store Connect for build processing status"
else
    log "set UPLOAD=1 to push the build (skipped)"
fi

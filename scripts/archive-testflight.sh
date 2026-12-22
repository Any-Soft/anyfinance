#!/usr/bin/env bash
# Archive AnyFinance for a device / TestFlight, optionally uploading to App Store Connect.
#
#   DEVELOPMENT_TEAM=<your team ID> ./scripts/archive-testflight.sh [--upload]
#
# Environment:
#   DEVELOPMENT_TEAM  required. Your Apple Developer team ID.
#   BUNDLE_ID         optional, default ai.anysoft.anyfinance.
#   ARCHIVE_PATH      optional, default /tmp/AnyFinance.xcarchive.
#   EXPORT_DIR        optional, default a temporary directory (only used with --upload).
#
# Entitlements: if ios/AnyFinance/AnyFinance.local.entitlements exists (gitignored), the archive is signed
# with it, so local FinanceKit / Associated Domains keys apply without editing the checked-in
# ios/AnyFinance/AnyFinance.entitlements. Otherwise the checked-in (empty) file is used.
#
# Runs on macOS with Xcode and XcodeGen. Nothing here is specific to one team or machine.
set -euo pipefail

usage() {
  cat >&2 <<USAGE
Usage: DEVELOPMENT_TEAM=<team ID> $0 [--upload]

  DEVELOPMENT_TEAM  required: your Apple Developer team ID
  BUNDLE_ID         optional: app bundle identifier (default: ai.anysoft.anyfinance)
  ARCHIVE_PATH      optional: where to write the .xcarchive (default: /tmp/AnyFinance.xcarchive)
  --upload          export the archive and upload it to App Store Connect
USAGE
}

UPLOAD=0
for arg in "$@"; do
  case "$arg" in
    --upload) UPLOAD=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $arg" >&2; usage; exit 2 ;;
  esac
done

if [ -z "${DEVELOPMENT_TEAM:-}" ]; then
  echo "error: DEVELOPMENT_TEAM is not set." >&2
  usage
  exit 2
fi

BUNDLE_ID="${BUNDLE_ID:-ai.anysoft.anyfinance}"
ARCHIVE_PATH="${ARCHIVE_PATH:-/tmp/AnyFinance.xcarchive}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_DIR="$ROOT/ios"
LOCAL_ENTITLEMENTS="AnyFinance/AnyFinance.local.entitlements"
CHECKED_IN_ENTITLEMENTS="AnyFinance/AnyFinance.entitlements"

command -v xcodegen >/dev/null 2>&1 || { echo "error: xcodegen not found. Install it with: brew install xcodegen" >&2; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "error: xcodebuild not found. This script needs macOS with Xcode." >&2; exit 1; }

cd "$IOS_DIR"
echo "==> Generating the Xcode project (xcodegen generate)"
xcodegen generate

if [ -f "$IOS_DIR/$LOCAL_ENTITLEMENTS" ]; then
  ENTITLEMENTS_REL="$LOCAL_ENTITLEMENTS"
  echo "==> Using local entitlements: ios/$LOCAL_ENTITLEMENTS"
else
  ENTITLEMENTS_REL="$CHECKED_IN_ENTITLEMENTS"
  echo "==> No ios/$LOCAL_ENTITLEMENTS found; using checked-in ios/$CHECKED_IN_ENTITLEMENTS"
fi

echo "==> Archiving $BUNDLE_ID (Release) to $ARCHIVE_PATH"
xcodebuild -project AnyFinance.xcodeproj -scheme AnyFinance -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE_PATH" \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  CODE_SIGN_ENTITLEMENTS="$ENTITLEMENTS_REL" -allowProvisioningUpdates archive

if [ "$UPLOAD" -eq 1 ]; then
  EXPORT_PLIST="$(mktemp -t AnyFinance-ExportOptions).plist"
  trap 'rm -f "$EXPORT_PLIST"' EXIT
  cat > "$EXPORT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>upload</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>$DEVELOPMENT_TEAM</string>
</dict>
</plist>
PLIST
  if command -v plutil >/dev/null 2>&1; then plutil -lint "$EXPORT_PLIST" >/dev/null; fi
  EXPORT_DIR="${EXPORT_DIR:-$(mktemp -d -t AnyFinance-export)}"
  echo "==> Uploading $ARCHIVE_PATH to App Store Connect (export path: $EXPORT_DIR)"
  xcodebuild -exportArchive -archivePath "$ARCHIVE_PATH" -exportOptionsPlist "$EXPORT_PLIST" \
    -exportPath "$EXPORT_DIR" -allowProvisioningUpdates
  echo "==> Upload finished."
else
  echo "==> Archive finished: $ARCHIVE_PATH (pass --upload to upload it to App Store Connect)"
fi

#!/usr/bin/env bash
# Build, sign and (optionally) notarize the macOS release artifacts:
#
#   $DIST/vectorcraft-<version>-macos-<arch>.dmg          VectorCraft.app on a drag-to-Applications DMG
#   $DIST/vectorcraft-cli-<version>-macos-<arch>.zip      the headless CLI
#
# Usage: packaging/macos/package.sh [--arch universal|aarch64|x86_64] [--skip-build]
# --skip-build uses prebuilt app and CLI binaries and builds the Finder extensions from this checkout.
#
# Signing (env):
#   MACOS_SIGN_IDENTITY   codesign identity (name or SHA-1). Default "-" = ad-hoc (local testing;
#                         Gatekeeper will reject the result on other Macs). In CI, import-cert.sh sets it.
#   MACOS_KEYCHAIN        keychain holding the identity (optional)
# Notarization (env; all three needed, and a real identity):
#   APPLE_ID, APPLE_PASSWORD (app-specific password), APPLE_TEAM_ID
set -euo pipefail
# shellcheck source=../env.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env.sh"
HERE="$ROOT/packaging/macos"

ARCH=universal
SKIP_BUILD=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch) ARCH="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    -h | --help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
case "$ARCH" in
  universal) TARGETS=(aarch64-apple-darwin x86_64-apple-darwin) ;;
  aarch64) TARGETS=(aarch64-apple-darwin) ;;
  x86_64) TARGETS=(x86_64-apple-darwin) ;;
  *) echo "unknown --arch $ARCH" >&2; exit 2 ;;
esac

# Keep in sync with LSMinimumSystemVersion in Info.plist.in.
export MACOSX_DEPLOYMENT_TARGET=11.0
IDENTITY="${MACOS_SIGN_IDENTITY:--}"
# Keep the fork and its beta separate from the upstream installation.
APP_NAME="VectorMe"
ZH_NAME="VectorMe"
if [[ -n "${VECTORCRAFT_BETA:-}" ]]; then
  # Accept VERSION=x.y.z-betaN, or an explicit positive beta number.
  number="${VECTORCRAFT_BETA_NUMBER:-${VERSION##*-beta}}"
  [[ "$number" =~ ^[1-9][0-9]*$ ]] || { echo 'Set VECTORCRAFT_BETA_NUMBER to the beta sequence number' >&2; exit 2; }
  VERSION="${VERSION%%-beta*}-beta$number"
  export VECTORCRAFT_DISPLAY_VERSION="${VERSION%%-beta*} Beta $number"
  APP_NAME+=" Beta"
  ZH_NAME+=" Beta"
fi
APP_EXECUTABLE="${VECTORCRAFT_APP_EXECUTABLE:-VectorMe}"
BUNDLE_ID="${VECTORCRAFT_BUNDLE_ID:-com.cybershenyi.vectorcraft${VECTORCRAFT_BETA:+.beta}}"
DOC_UTI="${VECTORCRAFT_DOC_UTI:-com.cybershenyi.vectorcraft.document}"
SHORT_VERSION="${VECTORCRAFT_SHORT_VERSION:-${VERSION%%-*}}"
WORK="$CARGO_TARGET_DIR/macos-package-${VERSION//[^a-zA-Z0-9.-]/_}"
APP="$WORK/$APP_NAME.app"
DMG="$DIST/VectorMe-$VERSION-macos-$ARCH.dmg"
CLI_ZIP="$DIST/vectorcraft-cli-$VERSION-macos-$ARCH.zip"

NOTARIZE=0
if [[ "$IDENTITY" = "-" ]]; then
  warn "macOS: ad-hoc signing (no MACOS_SIGN_IDENTITY); artifacts are not notarized"
elif [[ -n "${NOTARY_PROFILE:-}" ]]; then
  NOTARIZE=1
elif [[ -n "${APPLE_ID:-}" ]] && [[ -n "${APPLE_PASSWORD:-}" ]] && [[ -n "${APPLE_TEAM_ID:-}" ]]; then
  NOTARIZE=1
else
  warn "macOS: APPLE_ID / APPLE_PASSWORD / APPLE_TEAM_ID incomplete; signed but not notarized"
fi

echo "==> VectorMe $VERSION for macOS ($ARCH), identity: $IDENTITY, notarize: $NOTARIZE"

# ---- build -------------------------------------------------------------------------------------
args=(-p vectorcraft-ql)
if [[ "$SKIP_BUILD" = 0 ]]; then
  args+=(-p vectorcraft -p vectorcraft-cli)
fi
for t in "${TARGETS[@]}"; do
  args+=(--target "$t")
  # The split workflow supplies only the app and CLI. Require Cargo to materialize the
  # extension executables for this checkout instead of accepting loose files by name.
  if [[ "$SKIP_BUILD" = 1 ]]; then
    dir="$CARGO_TARGET_DIR/$t/release"
    rm -f "$dir/vectorcraft-ql-thumbnail" "$dir/vectorcraft-ql-preview"
  fi
done
(cd "$ROOT" && cargo build --release --locked "${args[@]}")

rm -rf "$WORK"
mkdir -p "$WORK/bin"
case "$ARCH" in
  universal) want_archs="arm64 x86_64" ;;
  aarch64)   want_archs="arm64" ;;
  x86_64)    want_archs="x86_64" ;;
esac
for bin in vectorcraft vectorcraft-cli vectorcraft-ql-thumbnail vectorcraft-ql-preview; do
  inputs=()
  for t in "${TARGETS[@]}"; do inputs+=("$CARGO_TARGET_DIR/$t/release/$bin"); done
  if [[ "${#inputs[@]}" -eq 1 ]]; then
    cp "${inputs[0]}" "$WORK/bin/$bin"
  else
    lipo -create -output "$WORK/bin/$bin" "${inputs[@]}"
  fi
  lipo -info "$WORK/bin/$bin"
  have_archs="$(lipo -archs "$WORK/bin/$bin" | tr ' ' '\n' | awk 'NF' | sort | paste -sd ' ' -)"
  if [[ "$have_archs" != "$want_archs" ]]; then
    echo "error: $bin architectures mismatch (want: $want_archs, has: $have_archs)" >&2
    exit 1
  fi
done

# ---- signing helpers ---------------------------------------------------------------------------
sign() {
  # Hardened runtime + secure timestamp for a real identity; ad-hoc can't be timestamped.
  local ts=(--timestamp)
  [[ "$IDENTITY" = "-" ]] && ts=(--timestamp=none)
  local kc=()
  [[ -n "${MACOS_KEYCHAIN:-}" ]] && kc=(--keychain "$MACOS_KEYCHAIN")
  codesign --force --sign "$IDENTITY" ${kc[@]+"${kc[@]}"} "${ts[@]}" "$@"
}

notarize() {
  local file="$1" out id status
  echo "==> notarizing $(basename "$file") (this can take a few minutes)"
  local auth=()
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    auth=(--keychain-profile "$NOTARY_PROFILE")
  else
    auth=(--apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID")
  fi
  out="$(xcrun notarytool submit "$file" "${auth[@]}" --wait --timeout 1h --output-format json)" || true
  echo "$out"
  id="$(printf '%s' "$out" | plutil -extract id raw -o - - 2>/dev/null || true)"
  status="$(printf '%s' "$out" | plutil -extract status raw -o - - 2>/dev/null || true)"
  if [[ "$status" != "Accepted" ]]; then
    if [[ -n "$id" ]]; then
      xcrun notarytool log "$id" "${auth[@]}" || true
    fi
    echo "error: notarization of $(basename "$file") failed (status: ${status:-unknown})" >&2
    exit 1
  fi
}

# `stapler staple` and `stapler validate` both fetch the ticket from Apple's CloudKit, and a dropped
# connection there (NSURLErrorDomain -1005, "Error 68") fails them although notarization worked.
# Both are idempotent, so retry with a pause; a missing or bad ticket still fails every try.
stapler_retry() {
  local try op="$1" target="$2"
  for try in 1 2 3 4; do
    xcrun stapler "$op" "$target" && return 0
    [[ "$try" = 4 ]] && break
    echo "stapler $op failed (try $try of 4); retrying in $((try * 20)) s" >&2
    sleep $((try * 20))
  done
  echo "error: stapler $op $(basename "$target") failed 4 times" >&2
  exit 1
}

# ---- VectorCraft.app ----------------------------------------------------------------------------
echo "==> assembling $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Executable and icon carry the display name (CFBundleExecutable / CFBundleIconFile).
cp "$WORK/bin/vectorcraft" "$APP/Contents/MacOS/$APP_EXECUTABLE"
# The CLI too, beside the app: the ArtCraft Launcher finds `vectorcraft-cli` next to the app's
# executable and registers `vectorcraft-cli mcp` for agents.
cp "$WORK/bin/vectorcraft-cli" "$APP/Contents/MacOS/vectorcraft-cli"
icon="$ROOT/assets/app-icon/vectornohelp.icns"
if [[ -n "${VECTORCRAFT_BETA:-}" ]]; then
  iconutil -c iconset "$icon" -o "$WORK/Beta.iconset"
  xcrun swift "$HERE/beta-icon.swift" "$WORK/Beta.iconset/"*.png
  iconutil -c icns "$WORK/Beta.iconset" -o "$WORK/Beta.icns"
  icon="$WORK/Beta.icns"
fi
cp "$icon" "$APP/Contents/Resources/VectorMe.icns"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHORT_VERSION@/$SHORT_VERSION/g" \
  -e "s/@BUILD_SHA@/${VECTORCRAFT_BUILD_SHA:-unknown}/g" \
  "$HERE/Info.plist.in" >"$APP/Contents/Info.plist"
# The template carries the upstream identity; the fork's names and bundle id are set here.
plist() { /usr/libexec/PlistBuddy -c "$1" "$APP/Contents/Info.plist"; }
plist "Set :CFBundleIconFile VectorMe"
plist "Set :UTExportedTypeDeclarations:0:UTTypeIconFile VectorMe"
plist "Set :CFBundleDisplayName \"$APP_NAME\""
plist "Set :CFBundleName \"$APP_NAME\""
plist "Set :CFBundleExecutable \"$APP_EXECUTABLE\""
plist "Set :CFBundleIdentifier \"$BUNDLE_ID\""
plist "Set :CFBundleDocumentTypes:1:CFBundleTypeName \"$APP_NAME Template\""
if [[ -n "${VECTORCRAFT_BETA:-}" ]]; then
  plist "Set :CFBundleDocumentTypes:0:LSHandlerRank Alternate"
  plist "Set :CFBundleDocumentTypes:1:LSHandlerRank Alternate"
fi
plist "Set :CFBundleDocumentTypes:0:CFBundleTypeName \"$APP_NAME Document\""
plist "Set :CFBundleDocumentTypes:0:LSItemContentTypes:0 \"$DOC_UTI\""
plist "Set :UTExportedTypeDeclarations:0:UTTypeIdentifier \"$DOC_UTI\""
plist "Set :UTExportedTypeDeclarations:0:UTTypeDescription \"$APP_NAME Document\""
for locale in en zh-Hans zh-Hant; do
  title="$ZH_NAME"
  if [[ "$locale" = en ]]; then title="$APP_NAME"; fi
  r="$APP/Contents/Resources/$locale.lproj"
  mkdir -p "$r"
  printf '"CFBundleName" = "%s";\n"CFBundleDisplayName" = "%s";\n' "$title" "$title" > "$r/InfoPlist.strings"
  plutil -lint "$r/InfoPlist.strings"
done
plutil -lint "$APP/Contents/Info.plist"
printf 'APPL????' >"$APP/Contents/PkgInfo"
# The craft-fonts fonts' licenses go in Resources with the other documentation.
copy_docs "$APP/Contents/Resources"
# The fonts the programs in Contents/MacOS read from ../Resources/fonts.
write_font_folder "$APP/Contents/Resources/fonts" "$APP/Contents/MacOS/$APP_EXECUTABLE" "$APP/Contents/MacOS/vectorcraft-cli"

# Sign inside-out: nested code first, then the bundle itself (no --deep on the final signature).
bash "$HERE/quicklook/stage.sh" "$APP" "$WORK/bin" "$VERSION"
for name in VectorCraftThumbnail VectorCraftPreview; do
  appex="$APP/Contents/PlugIns/$name.appex"
  sign --options runtime --entitlements "$HERE/quicklook/entitlements.plist" "$appex/Contents/MacOS/$name"
  sign --options runtime --entitlements "$HERE/quicklook/entitlements.plist" "$appex"
  codesign --verify --strict --verbose=2 "$appex"
done
# The bundled CLI is nested executable code; sign it before sealing the app bundle.
sign --options runtime --identifier "$BUNDLE_ID-cli" "$APP/Contents/MacOS/vectorcraft-cli"
sign --options runtime --entitlements "$HERE/entitlements.plist" "$APP/Contents/MacOS/$APP_EXECUTABLE"
sign --options runtime --entitlements "$HERE/entitlements.plist" "$APP"
codesign --verify --strict --deep --verbose=2 "$APP"

if [[ "$NOTARIZE" = 1 ]]; then
  ditto -c -k --keepParent "$APP" "$WORK/VectorMe-notarize.zip"
  notarize "$WORK/VectorMe-notarize.zip"
  stapler_retry staple "$APP"
  stapler_retry validate "$APP"
  spctl --assess --type execute -vvv "$APP"
fi

# ---- DMG ---------------------------------------------------------------------------------------
echo "==> building $DMG"
STAGE="$WORK/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
# Finder window layout: background, icon size and positions (packaging/macos/dmg/README.md).
mkdir -p "$STAGE/.background"
cp "$HERE/dmg/background.tiff" "$STAGE/.background/background.tiff"
cp "$HERE/dmg/DS_Store" "$STAGE/.DS_Store"
rm -f "$DMG"
# `hdiutil create -srcfolder` writes the files as they are. `makehybrid -hfs` gave every file a
# com.apple.FinderInfo, which `codesign --verify --strict` rejects as "Finder information, or
# similar detritus" on the app in the image and on a copy installed from it (#1085, as PdfCraft's
# storytold/pdfcraft#823). `create` attaches a device while it copies, which fails now and then on
# CI runners ("Resource busy"), so it gets a few tries. The volume name has no version: .DS_Store
# finds the background through an alias that includes it.
# Usage: hdiutil_retry <what> <hdiutil args…>; tries five times with growing pauses.
hdiutil_retry() {
  local what="$1" attempt
  shift
  for attempt in 1 2 3 4 5; do
    if hdiutil "$@"; then
      return 0
    fi
    [[ "$attempt" = 5 ]] && { echo "hdiutil $what failed 5 times" >&2; return 1; }
    echo "hdiutil $what failed (attempt $attempt of 5); retrying in $((attempt * 10))s" >&2
    sleep $((attempt * 10))
  done
}
hdiutil_retry create create -srcfolder "$STAGE" -volname "$APP_NAME" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG"
sign "$DMG"
codesign --verify --strict --verbose=2 "$DMG"
# The app inside the image must still pass --strict, so a makehybrid-style regression can't ship.
MOUNT="$(mktemp -d /private/tmp/vectorme-check.XXXXXX)"
trap 'rmdir "$MOUNT" 2>/dev/null || true' EXIT
hdiutil_retry attach attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null
if ! codesign --verify --strict --deep --verbose=2 "$MOUNT/$APP_NAME.app"; then
  hdiutil_retry detach detach "$MOUNT" >/dev/null || true
  exit 1
fi
hdiutil_retry detach detach "$MOUNT" >/dev/null
if [[ "$NOTARIZE" = 1 ]]; then
  notarize "$DMG"
  stapler_retry staple "$DMG"
  stapler_retry validate "$DMG"
  spctl --assess --type open --context context:primary-signature -vvv "$DMG"
fi

if [[ "${MACOS_APP_ONLY:-0}" = 1 ]]; then exit 0; fi

# ---- CLI ---------------------------------------------------------------------------------------
echo "==> building $CLI_ZIP"
CLI_DIR="$WORK/vectorcraft-cli-$VERSION-macos-$ARCH"
mkdir -p "$CLI_DIR"
cp "$WORK/bin/vectorcraft-cli" "$CLI_DIR/"
copy_docs "$CLI_DIR"
# The fonts the CLI reads from the `fonts` folder beside it.
cp -R "$APP/Contents/Resources/fonts" "$CLI_DIR/fonts"
sign --options runtime "$CLI_DIR/vectorcraft-cli"
codesign --verify --strict --verbose=2 "$CLI_DIR/vectorcraft-cli"
rm -f "$CLI_ZIP"
ditto -c -k --keepParent "$CLI_DIR" "$CLI_ZIP"
# A bare Mach-O can't carry a stapled ticket; Gatekeeper looks the notarization up online.
if [[ "$NOTARIZE" = 1 ]]; then notarize "$CLI_ZIP"; fi

HOST_ARCH="$(uname -m)"
if [[ "$ARCH" = universal || ( "$ARCH" = aarch64 && "$HOST_ARCH" = arm64 ) || ( "$ARCH" = x86_64 && "$HOST_ARCH" = x86_64 ) ]]; then
  "$WORK/bin/vectorcraft-cli" --version
elif [[ "$ARCH" = x86_64 ]] && arch -x86_64 /usr/bin/true 2>/dev/null; then
  arch -x86_64 "$WORK/bin/vectorcraft-cli" --version
else
  warn "macOS: skipped vectorcraft-cli --version (cannot execute $ARCH binary on $HOST_ARCH host without Rosetta)"
fi
echo "==> done"
ls -lh "$DMG" "$CLI_ZIP"

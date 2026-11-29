#!/bin/bash
# build script for mac apps

# set up code signing identities
[[ -n $DEVELOPMENT_TEAM ]] || DEVELOPMENT_TEAM=AWMJ8H4G7B
[[ -n $CODE_SIGN_IDENTITY ]] || CODE_SIGN_IDENTITY="Apple Development"

# set up packaging with nix & cachix
[[ -n $CACHIX_CACHE ]] || CACHIX_CACHE=chezbryan
[[ -n $PNAME ]] || PNAME=darwin-apps
STORE_PATH_FILE="$PNAME.txt"

set -euo pipefail

SET_DEVELOPMENT_TEAM=DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM"
SET_CODE_SIGN_IDENTITY=CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY"

FLAG_RELEASE=("-configuration" "Release")
FLAG_DERIVED_DATA=("-derivedDataPath" "./DerivedData")

PROJECT_DIR="$(dirname "$0")"
ARCHIVE_APPS=_archive/Applications
DERIVED_RELEASE=./DerivedData/Build/Products/Release

set -x

cd "$PROJECT_DIR"
trash "$ARCHIVE_APPS" || true
mkdir -p "$ARCHIVE_APPS"

# make sure we use `cp` from macos
# which supports the `-c` flag for clonefile
cp() { /bin/cp "$@"; }

(
  cd ./Quick-Chat
  UNIVERSAL=1 CODESIGN_IDENTITY="$CODE_SIGN_IDENTITY" ./scripts/build-app.sh
  /bin/cp -acf "build/Quick Chat.app" ../"$ARCHIVE_APPS"
)

(
  cd ./SleepBlocker
  # No Xcode project: the upstream Makefile compiles with `swiftc` into a
  # manually assembled .app and ad-hoc signs it; re-sign with the development
  # identity to match the rest of the archive.
  make
  codesign --force --deep --sign "$CODE_SIGN_IDENTITY" build/SleepBlocker.app
  /bin/cp -acf build/SleepBlocker.app ../"$ARCHIVE_APPS"
)

# (
#   cd ./ccswitchmulti
#
#   # Tauri app: pnpm frontend + cargo release build, then bundle CCSwitchMulti.app.
#   # Mirror ./.github/workflows/release.yml: Apple code signing stays on via
#   # APPLE_SIGNING_IDENTITY, but the upstream Tauri updater private key is not
#   # available locally, so disable updater artifact signing only.
#   for cmd in pnpm rustup; do
#     if ! command -v "$cmd" &>/dev/null; then
#       >&2 echo "# require $cmd: brew install $cmd"
#       exit 1
#     fi
#   done
#
#   rustup target add aarch64-apple-darwin
#
#   # sidecars built by release.yml (there as universal binaries via lipo)
#   cargo build \
#     --manifest-path src-tauri/Cargo.toml \
#     --bin codex-history-repairer \
#     --features history-repairer \
#     --target aarch64-apple-darwin \
#     --release
#
#   cargo build \
#     --manifest-path src-tauri/Cargo.toml \
#     --bin ccsm \
#     --target aarch64-apple-darwin \
#     --release
#
#   pnpm install --frozen-lockfile
#
#   APPLE_SIGNING_IDENTITY="$CODE_SIGN_IDENTITY" \
#     pnpm tauri build \
#       --target aarch64-apple-darwin \
#       --config ../_patches/ccswitchmulti-tauri-no-updater.json
#
#   APP=./src-tauri/target/aarch64-apple-darwin/release/bundle/macos/CCSwitchMulti.app
#   codesign --verify --deep --strict --verbose=2 "$APP"
#   /bin/cp -acf "$APP" ../"$ARCHIVE_APPS"
# )

(
  cd ./CodexBar
  # Refresh the widget's package cache while retaining its pinned versions.
  xcodebuild -resolvePackageDependencies \
    -project WidgetExtension/CodexBarWidgetExtension.xcodeproj \
    -scheme CodexBarWidgetExtension \
    -derivedDataPath .build/xcode-widget-extension-release \
    -onlyUsePackageVersionsFromResolvedFile
  CODEXBAR_SIGNING=adhoc \
  CODEXBAR_SKIP_LAUNCH_SMOKE=1 \
  APP_TEAM_ID="$DEVELOPMENT_TEAM" \
    ./Scripts/package_app.sh release
  /bin/cp -acf ./CodexBar.app ../"$ARCHIVE_APPS"
)

(
  cd ./LaunchManager
  xcodebuild -project LaunchManager.xcodeproj -scheme LaunchManager \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO
  /bin/cp -acf "$DERIVED_RELEASE"/LaunchManager.app ../"$ARCHIVE_APPS"
)

(
  cd ./AltTab

  # inject version through the current upstream build setting; see:
  # - ./.github/workflows/ci_cd.yml
  # - ./scripts/replace_environment_variables_in_app.sh
  version=$(git describe --tags --match='v*' | sed 's/^v//')

  xcodebuild -project alt-tab-macos.xcodeproj -scheme Release \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY" \
    MACOSX_DEPLOYMENT_TARGET=10.13 \
    CURRENT_PROJECT_VERSION="$version"
  /bin/cp -acf "$DERIVED_RELEASE"/AltTab.app ../"$ARCHIVE_APPS"
)

(
  cd ./Rectangle
  patch < ../_patches/Rectangle-asset-catalog-flags.patch
  xcodebuild -scheme Rectangle \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM"
  /bin/cp -acf "$DERIVED_RELEASE"/Rectangle.app ../"$ARCHIVE_APPS"
  git restore Rectangle.xcodeproj
)

(
  cd ./PixelPerfect/PixelPerfect

  xcodebuild -scheme "Pixel Perfect" \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  mv -f "$DERIVED_RELEASE"/"Pixel Perfect".app ../../"$ARCHIVE_APPS"
)

(
  cd ./MiddleClick
  patch < ../_patches/MiddleClick-dev-team.patch
  make
  /bin/cp -acf ./build/MiddleClick.app ../"$ARCHIVE_APPS"
  git restore Makefile build-config/ExportOptions.plist
)

(
  export PATH="/bin:$PATH" # use `/bin/PWD`
  cd ./Stats
  xcodebuild -scheme Stats \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/Stats.app ../"$ARCHIVE_APPS"
)

(
  cd ./Transmission
  xcodebuild -scheme Transmission \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/Transmission.app ../"$ARCHIVE_APPS"

  # remove some garbage generated during the build
  git submodule foreach --recursive git clean -fd
)

# # disabled: not working for the moment
# (
#   cd ./Battery-Toolkit
#   xcodebuild -scheme "Battery Toolkit"\
#     "${FLAG_RELEASE[@]}" \
#     "${FLAG_DERIVED_DATA[@]}" \
#     "$SET_DEVELOPMENT_TEAM" \
#     "$SET_CODE_SIGN_IDENTITY" \
#     BT_CODESIGN_CN="Apple Development: bryanlai@foxmail.com (VY3W9R894Q)"
#   /bin/cp -acf "$DERIVED_RELEASE"/"Battery Toolkit".app ../"$ARCHIVE_APPS"
# )

(
  cd ./TeXShop
  patch < ../_patches/TeXShop-fix-build.patch
  xcodebuild -scheme TeXShop \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/TeXShop.app ../"$ARCHIVE_APPS"
  git restore TeXShop.xcodeproj
)

(
  cd ./Amethyst
  amethyst_build=(-workspace Amethyst.xcworkspace -scheme Amethyst
    "${FLAG_RELEASE[@]}" "${FLAG_DERIVED_DATA[@]}" -onlyUsePackageVersionsFromResolvedFile)
  xcodebuild "${amethyst_build[@]}" -resolvePackageDependencies
  silica=./DerivedData/SourcePackages/checkouts/silica
  drag_patch="$PWD/../_patches/Amethyst-space-drag.patch"
  git -C "$silica" apply "$drag_patch"
  trap 'git -C "$silica" apply -R "$drag_patch"' EXIT
  git apply ../_patches/Amethyst-dont-lint.patch
  trap 'git apply -R ../_patches/Amethyst-dont-lint.patch; git -C "$silica" apply -R "$drag_patch"' EXIT
  xcodebuild "${amethyst_build[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/Amethyst.app ../"$ARCHIVE_APPS"
)

(
  cd ./Ice
  xcodebuild -scheme Ice \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM"
  /bin/cp -acf "$DERIVED_RELEASE"/Ice.app ../"$ARCHIVE_APPS"
)

(
  cd ./Maccy
  xcodebuild -scheme Maccy \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/Maccy.app ../"$ARCHIVE_APPS"
)

(
  if ! command -v pod &>/dev/null; then
    >&2 echo "# require cocoapods: brew install cocoapods"
    exit 1
  fi

  cd ./AutoMute
  patch < ../_patches/AutoMute-entitlements.patch
  pod install
  xcodebuild -workspace automute.xcworkspace -scheme AutoMute \
    -allowProvisioningUpdates \
    "${FLAG_RELEASE[@]}" \
    "${FLAG_DERIVED_DATA[@]}" \
    "$SET_DEVELOPMENT_TEAM" \
    "$SET_CODE_SIGN_IDENTITY"
  /bin/cp -acf "$DERIVED_RELEASE"/AutoMute.app ../"$ARCHIVE_APPS"
  git restore 'Pod*' '**.entitlements'
)

if ! command -v nix cachix &>/dev/null; then
  >&2 echo "# require nix & cachix for packaging & caching"
  exit 1
fi

nix store add --name "$PNAME" ./_archive > "$STORE_PATH_FILE"
git add --intent-to-add "$STORE_PATH_FILE"
cachix push "$CACHIX_CACHE" "$(cat "$STORE_PATH_FILE")"

# post the store path in github actions
# see: https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/workflow-commands-for-github-actions
echo "::notice title=nix-store-path::$(cat "$STORE_PATH_FILE")"
cat "$STORE_PATH_FILE"

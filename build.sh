#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Builds Ukishima, assembles the .app bundle, signs it and (with --install)
# installs it into /Applications.
#
# The bundle is staged in a temporary directory outside ~/Documents: folders synced
# by File Provider gain xattrs (com.apple.provenance etc.) that invalidate codesign.
set -euo pipefail
cd "$(dirname "$0")"

# The icon catalog and the bundle are staged in temp dirs; sweep both however
# the script ends.
ICON_TMP=""
STAGE_TMP=""

cleanup() {
    [[ -n "$ICON_TMP" ]] && rm -rf "$ICON_TMP"
    [[ -n "$STAGE_TMP" ]] && rm -rf "$STAGE_TMP"
    return 0
}
trap cleanup EXIT
# zsh runs the EXIT trap when the script is hung up, but not when it is
# interrupted or terminated; route those through exit so a Ctrl-C partway
# into the build sweeps like any other ending.
trap 'exit 1' INT TERM HUP

# Flags: --dev builds the local-only "Ukishima (Developer)" variant (its own
# bundle id, so it coexists with the official app); --install puts it in /Applications.
DEV=0
INSTALL=0
TEST=0
TEST_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --dev)     DEV=1 ;;
        --install) INSTALL=1 ;;
        --test)    TEST=1 ;;
        --test-suite=*) TEST=1; TEST_ARGS+=("--suite=${arg#*=}") ;;
        --list-tests) TEST=1; TEST_ARGS+=(--list) ;;
    esac
done

if (( DEV )); then
    APP_NAME="Ukishima (Developer)"
    EXECUTABLE="UkishimaDeveloper"
    APP_BUNDLE_ID="de.jblab.ukishima.dev"
    BUILD_VARIANT_FLAGS=(-D UKISHIMA_DEVELOPMENT)
    APP_OPTIMIZATION_FLAGS=(-Onone)
    BUILD_CONFIGURATION="debug"
else
    APP_NAME="Ukishima"
    EXECUTABLE="Ukishima"
    APP_BUNDLE_ID="de.jblab.ukishima"
    BUILD_VARIANT_FLAGS=()
    APP_OPTIMIZATION_FLAGS=(-O)
    BUILD_CONFIGURATION="release"
fi
FAN_HELPER_ID="$APP_BUNDLE_ID.fan-control"
# Now Playing is read through /usr/bin/perl loading this library; see
# Sources/NowPlayingAdapter. Staged under Contents/Frameworks, signed on its own.
NOW_PLAYING_ADAPTER_ID="$APP_BUNDLE_ID.now-playing"
NOW_PLAYING_ADAPTER="libUkishimaNowPlaying.dylib"
TARGET="arm64-apple-macosx26.0"
ENTITLEMENTS="Resources/Ukishima.entitlements"
LEGACY_IDENTITY="Ukishima Utils Signing"

developer_id_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep 'Developer ID Application' \
        | head -1 \
        | sed -E 's/.*"(.*)".*/\1/' || true
}

# A find-identity listing also names certificates codesign then rejects (an
# expired one fails the build with errSecInternalComponent), and -v excludes
# every self-signed one; ask codesign itself with a throwaway copy of /bin/echo.
legacy_identity_installed() {
    local probe signed=1
    # A locked keychain still lists its identities but cannot sign with them,
    # and this one is locked after every reboot; unlock it before asking.
    security unlock-keychain -p ukishima-signing \
        "$HOME/Library/Keychains/ukishima-signing.keychain-db" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$probe" \
        >/dev/null 2>&1 && signed=0
    rm -f "$probe"
    return $signed
}

# Any build that lands in /Applications needs a stable signature, not just the
# Developer one: macOS ties Accessibility and Screen Recording grants to the
# exact binary hash, so an ad-hoc rebuild orphans them while System Settings
# keeps showing them as granted, and no new prompt ever appears. A plain
# --install strands them under the released bundle id, on the app the user
# actually relies on. When no identity is installed, create the stable local one
# up front instead of falling through to ad-hoc — setup-signing.sh is free,
# offline and idempotent. Gating on the install rather than the variant keeps
# this off CI, where neither ci.yml nor release.yml passes --install.
if (( DEV || INSTALL )) && [[ -z "$(developer_id_identity)" ]] \
    && ! legacy_identity_installed; then
    echo "▸ No signing identity installed; creating the stable local one…"
    if ! ./Tools/setup-signing.sh; then
        echo "  ⚠ Tools/setup-signing.sh failed; signing ad-hoc instead." >&2
        echo "    Accessibility and Screen Recording grants will not survive rebuilds:" >&2
        echo "    System Settings will show them as granted while the app is not trusted." >&2
        echo "    After fixing the identity, clear the stale grant once with:" >&2
        echo "      tccutil reset Accessibility $APP_BUNDLE_ID" >&2
    fi
fi

codesign_with_timestamp_retry() {
    local attempt
    for attempt in 1 2 3; do
        if /usr/bin/codesign "$@"; then
            return 0
        fi
        if (( attempt < 3 )); then
            echo "  Developer ID signing failed; retrying ($((attempt + 1))/3)"
            sleep "$attempt"
        fi
    done
    return 1
}

write_swift_output_file_map() {
    local output_file="$1"
    local object_dir="$2"
    shift 2
    local source artifact

    {
        print -r -- "{"
        print -r -- "  \"\": {"
        print -r -- "    \"swift-dependencies\": \"$object_dir/master.swiftdeps\""
        print -r -- "  }"
        for source in "$@"; do
            artifact="${source//\//__}"
            artifact="${artifact%.swift}"
            print -r -- ","
            print -r -- "  \"$source\": {"
            print -r -- "    \"object\": \"$object_dir/$artifact.o\","
            print -r -- "    \"swift-dependencies\": \"$object_dir/$artifact.swiftdeps\""
            print -r -- "  }"
        done
        print -r -- "}"
    } > "$output_file"
}

sign_finder_new_file_extension() {
    local extension="$1/Contents/PlugIns/UkishimaFinderNewFile.appex"
    local identity="$2"
    [[ -d "$extension" ]] || return 0
    local options=(--force --strip-disallowed-xattrs
        --entitlements "$extension/Contents/Resources/Signing.entitlements" --sign "$identity")
    if [[ "${3:-0}" == "1" ]]; then
        codesign_with_timestamp_retry "${options[@]}" --options runtime --timestamp "$extension"
    else
        /usr/bin/codesign "${options[@]}" "$extension"
    fi
    /usr/bin/codesign --verify --strict "$extension"
}

finalize_installed_bundle_after_child() {
    local bundle="$1"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
    local devid
    devid="$(developer_id_identity)"

    echo "▸ Finalizing installed signature…"
    sleep 3
    if [[ -n "$devid" ]]; then
        sign_finder_new_file_extension "$bundle" "$devid" 1
        [[ -f "$helper" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$FAN_HELPER_ID" --sign "$devid" "$helper"
        [[ -f "$adapter" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$devid" "$adapter"
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$bundle/Contents/Resources/Signing.entitlements" --sign "$devid" "$bundle"
    elif legacy_identity_installed; then
        sign_finder_new_file_extension "$bundle" "$LEGACY_IDENTITY"
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign "$LEGACY_IDENTITY" "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$LEGACY_IDENTITY" "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$bundle"
    else
        sign_finder_new_file_extension "$bundle" -
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign - "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign - "$bundle"
    fi
    [[ -f "$helper" ]] && /usr/bin/codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && /usr/bin/codesign --verify --strict "$adapter"
    /usr/bin/codesign --verify --deep --strict "$bundle"
    echo "✓ Signature ready: $bundle"
}

if (( INSTALL && ! TEST )) && [[ "${UKISHIMA_INSTALL_CHILD:-0}" != "1" ]]; then
    UKISHIMA_INSTALL_CHILD=1 "$0" "$@"
    child_status=$?
    if (( child_status != 0 )); then
        exit "$child_status"
    fi
    finalize_installed_bundle_after_child "/Applications/$APP_NAME.app"
    exit 0
fi

# Prefer the macOS 26 SDK when present: the 27 SDK turns SwiftUI property wrappers
# into macros (SwiftUIMacros plugin) that the Command Line Tools cannot load yet.
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
if [[ -n "${DEVELOPER_DIR:-}" ]]; then
    SDK="$(xcrun --show-sdk-path)"
elif [[ -d "$PINNED_SDK" ]]; then
    SDK="$PINNED_SDK"
else
    SDK="$(xcrun --show-sdk-path)"
fi
SDK_COMPAT_FLAGS=()
VM_STATISTICS_COMPAT_FLAGS=(-I Sources/VMStatisticsCompat)
HID_EVENT_SYSTEM_FLAGS=(-I Sources/HIDEventSystem)
CORE_AUDIO_TAP_FLAGS=(-I Sources/CoreAudioTapCompat)
GIF_CODEC_FLAGS=(-I Sources/RecorderGIFCodec)
GIF_CODEC_OBJECTS=(build/objects/recorder-gif-codec/RecorderGIFCodec.o
                   build/objects/recorder-gif-codec/cgif_raw.o)
if [[ "$SDK" == "$PINNED_SDK" ]]; then
    # Swift 6.4 can read the SDK 26 interfaces when given their compiler version.
    SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend 6.3.2)
fi

# The defaults migrations under test need a real UserDefaults suite, and every
# suite leaves an empty plist in ~/Library/Preferences. The tests already clear
# the domains, but cfprefsd writes the emptied file back out around the time the
# process that owned it exits, so only a caller that outlives the run can remove
# them. `PreferenceNamespaceTests` scans every compiled Swift test file against
# these namespaces, which keeps this sweep complete without a second list.
discard_test_preferences() {
    local preferences="${1:-$HOME/Library/Preferences}" name attempt
    local survivors=0 quiet_passes=0
    # cfprefsd can recreate an emptied domain after the first removal. Require
    # two quiet checks, but keep a hard limit so persistent failures still fail CI.
    for attempt in {1..10}; do
        for name in "ukishima.tests." "de.jblab.ukishima.tests."; do
            rm -f "$preferences"/$name*.plist(N)
        done
        rm -f "$preferences/metrics-tests.plist"
        sleep 0.2
        survivors=$(find "$preferences" -maxdepth 1 \
            \( -name "ukishima.tests.*.plist" -o -name "de.jblab.ukishima.tests.*.plist" \
               -o -name "metrics-tests.plist" \) 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$survivors" == "0" ]]; then
            quiet_passes=$((quiet_passes + 1))
            if (( quiet_passes == 2 )); then return 0; fi
        else
            quiet_passes=0
        fi
    done
    echo "✗ test preferences did not settle in $preferences ($survivors remaining)" >&2
    return 1
}

# Standalone automated tests: pure contracts plus isolated disk, subprocess,
# keyboard-data and media fixtures. No application windows or device capture.
mkdir -p build/objects/recorder-gif-codec
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/RecorderGIFCodec.c -o "$GIF_CODEC_OBJECTS[1]"
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/vendor/cgif/cgif_raw.c -o "$GIF_CODEC_OBJECTS[2]"

if (( TEST )); then
    python3 Tests/generate_sources.py
    TEST_OBJECT_DIR="build/objects/tests"
    mkdir -p "$TEST_OBJECT_DIR"
    TEST_SOURCES=(
        Sources/Ukishima/Services/Media/MediaSupport.swift
        Sources/Ukishima/Services/EventTapSupport.swift
        Sources/Ukishima/Services/EventTap.swift
        Sources/Ukishima/Core/QuitProtectionSupport.swift
        Sources/Ukishima/Core/QuitProtectionStrings.swift
        Sources/Ukishima/Core/CalendarPermissionReader.swift
        Sources/Ukishima/Core/Defaults.swift
        Sources/Ukishima/Core/NotchStrings.swift
        Sources/Ukishima/Core/NotchTourStrings.swift
        Sources/Ukishima/Core/NotchEditorStrings.swift
        Sources/Ukishima/UI/Settings/NotchSettingsTabRow.swift
        Sources/Ukishima/Core/NotchActivityStrings.swift
        Sources/Ukishima/Services/Notch/NotchTimerSupport.swift
        Sources/Ukishima/Services/Notch/NotchAppFullscreen.swift
        Sources/Ukishima/Services/Notch/NotchTimerAlert.swift
        Sources/Ukishima/UI/Notch/NotchIslandAlert.swift
        Sources/Ukishima/Services/Notch/NotchAccessorySupport.swift
        Sources/Ukishima/Services/Notch/NotchAccessoryConnectionMonitor.swift
        Sources/Ukishima/Services/QuickTools/CameraPreviewSupport.swift
        Sources/Ukishima/Core/NotchMusicExtrasStrings.swift
        Sources/Ukishima/Core/NotchClipboardSizeStrings.swift
        Sources/Ukishima/Services/Notch/NotchLyricsSupport.swift
        Sources/Ukishima/Services/Notch/NotchQueueSupport.swift
        Sources/Ukishima/Services/Notch/NotchPreferredPlayer.swift
        Sources/Ukishima/Core/NotchFilesStrings.swift
        Sources/Ukishima/Core/NotchWatchStrings.swift
        Sources/Ukishima/Services/Notch/NotchWatchSupport.swift
        Sources/Ukishima/Core/NotchMascotStrings.swift
        Sources/Ukishima/Services/Notch/NotchMascotSupport.swift
        Sources/Ukishima/Services/CommandBar/CommandBarDropletMotion.swift
        Sources/Ukishima/Services/Notch/NotchFileToolsSupport.swift
        Sources/Ukishima/Services/Notch/NotchDownloadSupport.swift
        Sources/Ukishima/Services/Notch/NotchDownloadProgressObserver.swift
        Sources/Ukishima/Core/NotchCalendarStrings.swift
        Sources/Ukishima/Core/NotchNotificationStrings.swift
        Sources/Ukishima/Core/NotchGestureStrings.swift
        Sources/Ukishima/Core/NotchAgentStrings.swift
        Sources/Ukishima/Core/CodexAccountStrings.swift
        Sources/Ukishima/Core/ClaudeAccountStrings.swift
        Sources/Ukishima/Services/Notch/NotchAgentSupport.swift
        Sources/Ukishima/Core/NotchLockScreenStrings.swift
        Sources/Ukishima/Services/Notch/NotchLockScreenSupport.swift
        Sources/Ukishima/Services/AgentUsage/AgentUsageModels.swift
        Sources/Ukishima/Services/AgentUsage/AgentPricing.swift
        Sources/Ukishima/Services/AgentUsage/AgentLogObject.swift
        Sources/Ukishima/Services/AgentUsage/AgentLogParser.swift
        Sources/Ukishima/Services/AgentUsage/Harness/AgentHarnessReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/ClaudeReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/CodexReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/OpenCodeReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/CopilotReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/CursorReader.swift
        Sources/Ukishima/Services/AgentUsage/Harness/CursorTranscriptAccess.swift
        Sources/Ukishima/Services/AgentUsage/AgentUsageSummary.swift
        Sources/Ukishima/Services/AgentUsage/AgentUsageStore.swift
        Sources/Ukishima/Services/AgentUsage/AgentUsageArchive.swift
        Sources/Ukishima/Services/AgentUsage/AgentClaudeAppUsage.swift
        Sources/Ukishima/Services/AgentUsage/AgentCLIConversation.swift
        Sources/Ukishima/Services/AgentUsage/AgentClaudeServer.swift
        Sources/Ukishima/Services/AgentUsage/ClaudeAccountProfile.swift
        Sources/Ukishima/Services/AgentUsage/AgentCodexServer.swift
        Sources/Ukishima/Services/AgentUsage/CodexAccountLimits.swift
        Sources/Ukishima/Services/AgentUsage/CodexProfileLimitsService.swift
        Sources/Ukishima/Services/AgentUsage/AgentOpenCodeReader.swift
        Sources/Ukishima/Services/Notch/NotchGestureSupport.swift
        Sources/Ukishima/Services/Notch/NotchSectionPaging.swift
        Sources/Ukishima/Services/Notch/NotchSliderEditing.swift
        Sources/Ukishima/Services/Notch/NotchNotificationSupport.swift
        Sources/Ukishima/Services/Notch/NotchNotificationReaderCore.swift
        Sources/Ukishima/Services/Notch/NotchCalendarSupport.swift
        Sources/Ukishima/Services/Notch/NotchKeepAwakeSupport.swift
        Sources/Ukishima/Services/Notch/NotchSupport.swift
        Sources/Ukishima/Services/Notch/NotchMenuBarSpace.swift
        Sources/Ukishima/Services/Notch/NotchAudioLevelSupport.swift
        Sources/Ukishima/Services/Notch/NotchVolumeKeyGate.swift
        Sources/Ukishima/Services/Notch/NotchMusicSupport.swift
        Sources/Ukishima/UI/Notch/NotchDecorativeClock.swift
        Sources/Ukishima/Services/Notch/NotchBrowserArtworkSupport.swift
        Sources/Ukishima/UI/Notch/NotchEqualizerBars.swift
        Sources/Ukishima/UI/Notch/NotchScrollEdgeFade.swift
        Sources/Ukishima/UI/Notch/NotchAgentComponents.swift
        Sources/Ukishima/UI/Notch/NotchAgentAnimationView.swift
        Sources/Ukishima/UI/WindowVisibilityReader.swift
        Sources/Ukishima/Services/Notch/NotchMusicAutomationSupport.swift
        Sources/Ukishima/Services/Notch/NotchMusicAutomation.swift
        Sources/Ukishima/Services/Notch/NotchPlaybackSource.swift
        Sources/Ukishima/Services/Notch/NotchPlaybackCommand.swift
        Sources/Ukishima/Services/Notch/NotchMusicCommandWriter.swift
        Sources/Ukishima/Core/FeatureCatalog.swift
        Sources/Ukishima/Core/FeaturePresets.swift
        Sources/Ukishima/Core/FeatureHubStrings.swift
        Sources/Ukishima/Core/MixerScreenSharingStrings.swift
        Sources/Ukishima/Core/ShortcutSettingsStrings.swift
        Sources/Ukishima/Core/SwitcherShortcutStrings.swift
        Sources/Ukishima/Core/SettingsBackupSupport.swift
        Sources/Ukishima/Core/BackupStrings.swift
        Sources/Ukishima/Core/SnippetStrings.swift
        Sources/Ukishima/Core/AlertSoundStrings.swift
        Sources/Ukishima/Core/BrightnessStrings.swift
        Sources/Ukishima/Core/MediaImageStrings.swift
        Sources/Ukishima/Core/QuickToggleStrings.swift
        Sources/Ukishima/Core/ScreenshotStrings.swift
        Sources/Ukishima/Core/RecentCaptureStrings.swift
        Sources/Ukishima/Core/RecorderStrings.swift
        Sources/Ukishima/Core/RecorderShareStrings.swift
        Sources/Ukishima/Core/CameraPreviewStrings.swift
        Sources/Ukishima/Core/WallpaperStrings.swift
        Sources/Ukishima/Services/Wallpaper/WallpaperSupport.swift
        Sources/Ukishima/UI/MenuPanel/WallpaperThumbnailView.swift
        Sources/Ukishima/Core/ScratchpadStrings.swift
        Sources/Ukishima/Core/FinderRenameStrings.swift
        Sources/Ukishima/Core/FinderNewFileStrings.swift
        Sources/Ukishima/Core/FinderNewFileSupport.swift
        Sources/FinderNewFileExtension/FinderNewFileExtension.swift
        Sources/Ukishima/Services/Finder/FinderNewFileCreator.swift
        Sources/Ukishima/Core/CommandBarStrings.swift
        Sources/Ukishima/Core/FeedbackStrings.swift
        Sources/Ukishima/Core/RadialMenuStrings.swift
        Sources/Ukishima/Core/MenuBarAppearanceStrings.swift
        Sources/Ukishima/Core/AppAppearance.swift
        Sources/Ukishima/Core/AppearanceStrings.swift
        Sources/Ukishima/Core/GeneralSettingsStrings.swift
        Sources/Ukishima/Core/SettingsPageStrings.swift
        Sources/Ukishima/Core/BatteryTimeStrings.swift
        Sources/Ukishima/Core/CPUCoreStrings.swift
        Sources/Ukishima/Core/MonitorLayoutStrings.swift
        Sources/Ukishima/Core/KeepAwakeStrings.swift
        Sources/Ukishima/Core/BluetoothSleepStrings.swift
        Sources/Ukishima/Core/PermissionGuideStrings.swift
        Sources/Ukishima/Core/FanControlStrings.swift
        Sources/Ukishima/Core/ConnectedDevicesStrings.swift
        Sources/Ukishima/Services/FanControl/FanControlSupport.swift
        Sources/Ukishima/Services/FanControl/FanControlResumeSupport.swift
        Sources/Ukishima/Services/Snippets/TextSnippetSupport.swift
        Sources/Ukishima/Services/RadialMenu/RadialMenuSupport.swift
        Sources/Ukishima/Services/QuickTools/ScratchpadSupport.swift
        Sources/Ukishima/Services/QuickTools/ScratchpadStore.swift
        Sources/Ukishima/Services/KillProcess/KillProcessSupport.swift
        Sources/Ukishima/Services/Recorder/RecorderSupport.swift
        Sources/Ukishima/Services/Recorder/RecorderSampleTiming.swift
        Sources/Ukishima/Services/Recorder/RecorderWriter.swift
        Sources/Ukishima/Services/Recorder/RecorderCaptureEngine.swift
        Sources/Ukishima/Core/RecorderExportStrings.swift
        Sources/Ukishima/Core/RecorderExportFormatStrings.swift
        Sources/Ukishima/Services/Recorder/RecorderComposer.swift
        Sources/Ukishima/Services/Recorder/RecorderComposerPlan.swift
        Sources/Ukishima/Services/Recorder/RecorderCursorSprite.swift
        Sources/Ukishima/Services/Recorder/RecorderTextRenderer.swift
        Sources/Ukishima/Services/Recorder/RecorderImageRenderer.swift
        Sources/Ukishima/Services/Recorder/RecorderExporter.swift
        Sources/Ukishima/Services/Recorder/RecorderGIFClipboard.swift
        Sources/Ukishima/Services/Recorder/RecorderGIFWriter.swift
        Sources/Ukishima/Services/Recorder/RecorderFastGIFWriter.swift
        Sources/Ukishima/Services/Recorder/RecorderGIFWorkspace.swift
        Sources/Ukishima/Services/Recorder/RecorderComposition.swift
        Sources/Ukishima/Services/Recorder/RecordingSharingSupport.swift
        Sources/Ukishima/Services/PrivateFileStore.swift
        Sources/Ukishima/Services/Recorder/RecorderTakeStore.swift
        Sources/Ukishima/Services/Recorder/RecorderPresetImageStore.swift
        Sources/Ukishima/Services/Recorder/RecorderMotion.swift
        Sources/Ukishima/Services/Recorder/RecorderPointerTrack.swift
        Sources/Ukishima/Services/Recorder/RecorderTypingTrack.swift
        Sources/Ukishima/Services/Recorder/RecorderTimeline.swift
        Sources/Ukishima/Services/Recorder/RecorderTextOverlay.swift
        Sources/Ukishima/Services/Recorder/RecorderImageOverlay.swift
        Sources/Ukishima/Services/Recorder/RecorderBlurRegion.swift
        Sources/Ukishima/Services/Recorder/RecorderEditDocument.swift
        Sources/Ukishima/Core/AppInfo.swift
        Sources/Ukishima/Core/GlobalShortcut.swift
        Sources/Ukishima/Core/SymbolicHotKeys.swift
        Sources/Ukishima/Services/SystemShortcutTakeoverSupport.swift
        Sources/Ukishima/Core/Localization.swift
        Sources/Ukishima/Core/Localizations/Strings+*.swift
        Sources/Ukishima/Core/FeatureStrings.swift
        Sources/Ukishima/Core/KillProcessStrings.swift
        Sources/Ukishima/Core/PortManagerStrings.swift
        Sources/Ukishima/Core/WhatsAppDownloadStrings.swift
        Sources/Ukishima/Core/WhatsAppOrganizerStrings.swift
        Sources/Ukishima/Core/ReleaseNotes.swift
        Sources/Ukishima/Core/ReleaseDigest.swift
        Sources/Ukishima/Core/ReleaseChangeAliases.swift
        Sources/Ukishima/Core/WhatsNewStrings.swift
        Sources/Ukishima/Core/URLCleaning.swift
        Sources/Ukishima/Services/URLCleanerLinkMetadata.swift
        Sources/Ukishima/Services/GeneralPasteboardAccess.swift
        Sources/Ukishima/Services/Clipboard/ClipboardHistoryWrite.swift
        Sources/Ukishima/Services/Audio/AirPlayRouteManager.swift
        Sources/Ukishima/Services/Audio/MixerRoutingSupport.swift
        Sources/Ukishima/Services/Audio/MusicLaunchSupport.swift
        Sources/Ukishima/Services/Bluetooth/BluetoothSleepSupport.swift
        Sources/Ukishima/UI/MenuPanel/MixerPercentNativeTextField.swift
        Sources/Ukishima/UI/MenuPanel/MixerAppDragSource.swift
        Sources/Ukishima/Services/Audio/BoostLimiter.swift
        Sources/Ukishima/Services/Audio/MixerRender.swift
        Sources/Ukishima/Services/Audio/PreciseVolumeRollerSupport.swift
        Sources/Ukishima/Services/DockPreview/DockPreviewSupport.swift
        Sources/Ukishima/Services/DockPreview/DockAutohideHold.swift
        Sources/Ukishima/Services/SpacesOrder/SpacesOrderHold.swift
        Sources/Ukishima/Services/Homebrew/HomebrewSupport.swift
        Sources/Ukishima/Services/Homebrew/HomebrewEnvironment.swift
        Sources/Ukishima/Services/Homebrew/HomebrewManager.swift
        Sources/Ukishima/UI/MenuPanel/PanelHomebrewFilterPicker.swift
        Sources/Ukishima/UI/HomebrewOperationStatusView.swift
        Sources/Ukishima/Services/AppUpdates/AppUpdatesSupport.swift
        Sources/Ukishima/Services/AppUpdates/AppUpdateFeedSupport.swift
        Sources/Ukishima/Core/AppUpdateStrings.swift
        Sources/Ukishima/Core/DiskImageInstallerStrings.swift
        Sources/Ukishima/Services/DiskImageInstaller/DiskImageInstallerSupport.swift
        Sources/Ukishima/UI/NonModalAlert.swift
        Sources/Ukishima/Services/Clipboard/ClipboardHistorySupport.swift
        Sources/Ukishima/Services/ThumbnailCache.swift
        Sources/Ukishima/Core/ColorValue.swift
        Sources/Ukishima/Services/Clipboard/ClipboardAutoClearSupport.swift
        Sources/Ukishima/Services/AutoQuit/AutoQuitSupport.swift
        Sources/Ukishima/Core/AutoQuitDockAppsStrings.swift
        Sources/Ukishima/Services/Shelf/ShelfSupport.swift
        Sources/Ukishima/Services/Shelf/ShelfFilePromiseTransfer.swift
        Sources/Ukishima/Core/ShelfPromiseDeliveryStrings.swift
        Sources/Ukishima/Services/Finder/FinderRenameSupport.swift
        Sources/Ukishima/Services/Update/UpdateInstallerSupport.swift
        Sources/Ukishima/Services/Update/UpdateServiceSupport.swift
        Sources/Ukishima/Services/InstalledApps.swift
        Sources/Ukishima/Services/LaunchAtLoginSupport.swift
        Sources/Ukishima/UI/Settings/SettingsSearchSupport.swift
        Sources/Ukishima/UI/Settings/SettingsSidebarSupport.swift
        Sources/Ukishima/UI/Settings/FeatureVisibilitySupport.swift
        Sources/Ukishima/UI/Onboarding/WhatsNewSupport.swift
        Sources/Ukishima/UI/Settings/SettingsWindow.swift
        Sources/Ukishima/Core/SettingsNavigationStrings.swift
        Sources/Ukishima/App/MenuBarSpacingSupport.swift
        Sources/Ukishima/App/MenuBarAllowanceSupport.swift
        Sources/Ukishima/App/ReopenRequestSupport.swift
        Sources/Ukishima/App/StatusItemAnchorSupport.swift
        Sources/Ukishima/Services/DockClick/DockClickSupport.swift
        Sources/Ukishima/Services/Finder/CutPasteProgressSupport.swift
        Sources/Ukishima/Services/Finder/CutPastePrivilegeSupport.swift
        Sources/Ukishima/Services/Finder/FinderPasteImageSupport.swift
        Sources/Ukishima/Services/MiddleClick/MiddleClickSupport.swift
        Sources/Ukishima/Services/MouseNavigation/MouseNavigationSupport.swift
        Sources/Ukishima/Services/MouseNavigation/MouseNavigationKeys.swift
        Sources/Ukishima/Services/MouseButtons/MouseButtonShortcutSupport.swift
        Sources/Ukishima/Services/MouseButtons/MouseSpacesGestureSupport.swift
        Sources/Ukishima/Services/MouseClickDebounce/MouseClickDebounceSupport.swift
        Sources/Ukishima/Services/MouseExceptions/MouseAppExceptionSupport.swift
        Sources/Ukishima/Services/MouseExceptions/MouseAppExceptions.swift
        Sources/Ukishima/Services/WindowServerSupport.swift
        Sources/Ukishima/Services/WindowMaximizerSupport.swift
        Sources/Ukishima/Core/MouseButtonStrings.swift
        Sources/Ukishima/Core/MouseClickDebounceStrings.swift
        Sources/Ukishima/Core/MouseExceptionStrings.swift
        Sources/Ukishima/Core/ClipboardIgnoredAppsStrings.swift
        Sources/Ukishima/Core/ClipboardRetentionStrings.swift
        Sources/Ukishima/Core/WindowLayoutIgnoredAppsStrings.swift
        Sources/Ukishima/Services/WindowLayout/WindowLayoutIgnoredApps.swift
        Sources/Ukishima/Core/WindowPreviewExclusionStrings.swift
        Sources/Ukishima/Core/WindowMaximizerExclusionStrings.swift
        Sources/Ukishima/Core/DiskExclusionStrings.swift
        Sources/Ukishima/Core/SwitcherAppRulesStrings.swift
        Sources/Ukishima/Services/QuickTools/QuickToolsSupport.swift
        Sources/Ukishima/Services/CommandBar/CommandBarSupport.swift
        Sources/Ukishima/Services/CommandBar/CommandBarPreferences.swift
        Sources/Ukishima/Services/CommandBar/CommandBarUnitCatalog.swift
        Sources/Ukishima/Services/CommandBar/CommandBarExpressions.swift
        Sources/Ukishima/Services/CommandBar/CommandBarCalculator.swift
        Sources/Ukishima/Services/CommandBar/CommandBarColors.swift
        Sources/Ukishima/Services/CommandBar/CommandBarEmoji.swift
        Sources/Ukishima/Services/CommandBar/CommandBarLinks.swift
        Sources/Ukishima/Services/CommandBar/CommandBarDates.swift
        Sources/Ukishima/Services/CommandBar/CommandBarRowShortcuts.swift
        Sources/Ukishima/Services/CommandBar/CommandBarSystemSettingsSupport.swift
        Sources/Ukishima/Services/CommandBar/CommandBarFileSearchSupport.swift
        Sources/Ukishima/Services/CommandBar/CommandBarQueryMemory.swift
        Sources/Ukishima/Services/SpotlightNamesSupport.swift
        Sources/Ukishima/Services/QuickTools/MicMuteSupport.swift
        Sources/Ukishima/Services/QuickTools/QuickTogglesSupport.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotCapturePolicy.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotSupport.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotCanvasSupport.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotImageImport.swift
        Sources/Ukishima/Services/Media/MediaImageProcessing.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotImageFile.swift
        Sources/Ukishima/UI/Settings/ScreenCaptureToolPicker.swift
        Sources/Ukishima/UI/Settings/MonitorToken.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotRenderer.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotImageLayerRendering.swift
        Sources/Ukishima/Services/QuickTools/RecentCaptureStore.swift
        Sources/Ukishima/Services/QuickTools/ScreenshotSharingSupport.swift
        Sources/Ukishima/Services/QuickTools/WindowActivationPolicy.swift
        Sources/Ukishima/Services/KeyboardDebounce/KeyboardDebounceSupport.swift
        Sources/Ukishima/Services/SuperKey/SuperKeySupport.swift
        Sources/Ukishima/Services/SuperKey/SuperKeyMappingGuard.swift
        Sources/Ukishima/Core/SuperKeyStrings.swift
        Sources/Ukishima/Core/InputSourceSelection.swift
        Sources/Ukishima/Services/SessionActivity.swift
        Sources/Ukishima/Services/SessionActivitySupport.swift
        Sources/Ukishima/Services/EventTimestamp.swift
        Sources/Ukishima/Services/OwnKeyEvent.swift
        Sources/Ukishima/Services/ScrollWheelSupport.swift
        Sources/Ukishima/Services/HorizontalWheelScrolling.swift
        Sources/Ukishima/UI/DragSelectionWheel.swift
        Sources/Ukishima/Services/SmoothScrollSupport.swift
        Sources/Ukishima/Services/MouseAcceleration/MouseAccelerationSupport.swift
        Sources/Ukishima/Services/FocusFollowsMouse/FocusFollowsMouseSupport.swift
        Sources/Ukishima/Services/AssistiveKeyboard.swift
        Sources/Ukishima/Services/Switcher/SwitcherModels.swift
        Sources/Ukishima/Services/Switcher/WindowServerCaptureQueue.swift
        Sources/Ukishima/Services/Switcher/SwitcherSupport.swift
        Sources/Ukishima/Services/Switcher/SwitcherExclusiveFullscreenWatch.swift
        Sources/Ukishima/Services/Switcher/SpaceHopSupport.swift
        Sources/Ukishima/Services/Switcher/WindowUseOrder.swift
        Sources/Ukishima/Services/Switcher/WindowEnumeratorAccessibilityPrefetch.swift
        Sources/Ukishima/Services/Metrics/MetricFormat.swift
        Sources/Ukishima/Services/Metrics/VMStatisticsDecoder.swift
        Sources/Ukishima/Services/KeepAwakeAutomationSupport.swift
        Sources/Ukishima/Services/SudoersSupport.swift
        Sources/Ukishima/Services/Metrics/BatteryTimeSupport.swift
        Sources/Ukishima/Services/Metrics/BatteryPowerSupport.swift
        Sources/Ukishima/Services/BoundedProcessRunner.swift
        Sources/Ukishima/Services/DetachedProcess.swift
        Sources/Ukishima/Services/ShellSupport.swift
        Sources/Ukishima/Services/PortManager/PortManagerSupport.swift
        Sources/Ukishima/Services/Metrics/NetworkProcessSupport.swift
        Sources/Ukishima/Services/Metrics/NetworkSampler.swift
        Sources/Ukishima/Services/Metrics/NetworkAddressService.swift
        Sources/Ukishima/Services/Metrics/SpeedTest.swift
        Sources/Ukishima/Services/Metrics/PeripheralBatterySampler.swift
        Sources/Ukishima/Services/Metrics/PeripheralBatterySupport.swift
        Sources/Ukishima/Services/Metrics/DiskSupport.swift
        Sources/Ukishima/Services/Metrics/MonitorSamplingPolicy.swift
        Sources/Ukishima/Services/Metrics/USBDeviceSampler.swift
        Sources/Ukishima/Services/Metrics/CPUCoreSampler.swift
        Sources/Ukishima/Services/Metrics/MaxCapacityProbe.swift
        Sources/Ukishima/Services/Metrics/TemperatureSensorSelector.swift
        Sources/Ukishima/Services/Metrics/SustainedAlertGate.swift
        Sources/Ukishima/Services/WindowLayout/WindowLayoutSupport.swift
        Sources/Ukishima/Services/WindowLayout/WindowStageManagerSupport.swift
        Sources/Ukishima/Core/WindowStageManagerStrings.swift
        Sources/Ukishima/Core/WindowEdgeSnapRestoreStrings.swift
        Sources/Ukishima/Services/WindowLayout/WindowGestureSupport.swift
        Sources/Ukishima/Core/WindowDirectionalStrings.swift
        Sources/Ukishima/Core/PointerDisplayStrings.swift
        Sources/Ukishima/Core/GraphScaleStrings.swift
        Sources/Ukishima/Core/NotchLowBatteryStrings.swift
        Sources/Ukishima/Services/CleaningMode/CleaningUnlockCounter.swift
        Sources/Ukishima/Services/CleaningMode/CleaningMouseReleaseGate.swift
        Sources/Ukishima/Services/Display/ExtraBrightnessSupport.swift
        Sources/Ukishima/Services/Display/BrightnessSupport.swift
        Sources/Ukishima/Services/Display/MonitorVolumeKeySettings.swift
        Sources/Ukishima/Services/Display/LidDimmingSupport.swift
        Sources/Ukishima/Services/Cleaner/CleanerSupport.swift
        Sources/Ukishima/Services/Cleaner/CleanerPolicy.swift
        Sources/Ukishima/Services/Cleaner/CleanerSchedule.swift
        Sources/Ukishima/Services/Uninstall/UninstallerSupport.swift
        Sources/Ukishima/Services/ManagedDownloads/WhatsAppDownloadSupport.swift
        Sources/Ukishima/Core/SecureInputSupport.swift
        Tests/*.swift
        build/generated-tests/*.swift
    )
    TEST_OUTPUT_FILE_MAP="$TEST_OBJECT_DIR/output-file-map.json"
    write_swift_output_file_map "$TEST_OUTPUT_FILE_MAP" "$TEST_OBJECT_DIR" "${TEST_SOURCES[@]}"
    echo "▸ Building & running tests against $(basename "$SDK")…"
    swiftc -Onone -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
        -module-name UkishimaTests -output-file-map "$TEST_OUTPUT_FILE_MAP" \
        -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
        "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
        "${TEST_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o build/metrics-tests
    test_status=0
    ./build/metrics-tests "${TEST_ARGS[@]}" || test_status=$?
    if (( ${#TEST_ARGS} == 0 )); then
        ./Tests/PreferenceCleanupTests.sh || test_status=1
        ./Tests/UninstallSpacesTests.sh || test_status=1
        ./Tests/FinderExtensionUninstallTests.sh || test_status=1
        ./Tests/DeveloperInstallIsolationTests.sh || test_status=1
    fi
    discard_test_preferences || test_status=1
    exit $test_status
fi

echo "▸ Compiling ($BUILD_CONFIGURATION) against $(basename "$SDK")…"
APP_SOURCES=(Sources/Ukishima/**/*.swift)
if (( ! DEV )); then
    # A release starts from an empty build directory, so nothing an earlier
    # build left behind (an old icon catalog, a staged bundle) can reach it.
    # Only the compiler's incremental records stay: they rebuild whatever
    # changed since, and a fresh checkout has none.
    find build -mindepth 1 -maxdepth 1 ! -name objects -exec rm -rf {} + 2>/dev/null || true
fi
APP_OBJECT_DIR="build/objects/$EXECUTABLE"
mkdir -p build "$APP_OBJECT_DIR"
APP_OUTPUT_FILE_MAP="$APP_OBJECT_DIR/output-file-map.json"
write_swift_output_file_map "$APP_OUTPUT_FILE_MAP" "$APP_OBJECT_DIR" "${APP_SOURCES[@]}"
# Without -j the driver compiles one file at a time, and without batch mode
# each file's compiler parses the whole module again: a clean release took a
# quarter of an hour. Batches share that work and run on every core, and the
# optimization stays per file, as before.
swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
    -output-file-map "$APP_OUTPUT_FILE_MAP" \
    -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" \
    "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
    "${BUILD_VARIANT_FLAGS[@]}" \
    "${APP_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o "build/$EXECUTABLE"
# Process-tap weak-import check skipped: Ukishima requires macOS 26.

echo "▸ Compiling Finder New File extension…"
swiftc -O -parse-as-library -application-extension -emit-executable \
    -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    Sources/FinderNewFileExtension/FinderNewFileExtension.swift \
    Sources/Ukishima/Core/FinderNewFileSupport.swift \
    Sources/Ukishima/Core/FinderNewFileStrings.swift \
    -framework AppKit -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain \
    -o build/UkishimaFinderNewFile

echo "▸ Compiling protected fan helper…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    Sources/Ukishima/Services/FanControl/FanControlSupport.swift \
    Sources/Ukishima/Services/FanControl/FanControlXPC.swift \
    Sources/Ukishima/Services/SystemMonitor/SMCClient.swift \
    Sources/Ukishima/Services/Metrics/TemperatureSensorSelector.swift \
    Sources/Ukishima/Services/FanControl/FanControlHardware.swift \
    Sources/FanControlHelper/main.swift \
    -o "build/$FAN_HELPER_ID"
"build/$FAN_HELPER_ID" --selftest

echo "▸ Compiling Now Playing adapter…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" -emit-library \
    -module-name UkishimaNowPlaying \
    Sources/NowPlayingAdapter/NowPlayingAdapter.swift \
    Sources/NowPlayingAdapter/NowPlayingQueue.swift \
    Sources/NowPlayingAdapter/NowPlayingSelection.swift \
    Sources/Ukishima/Services/Notch/NotchPlaybackSource.swift \
    Sources/Ukishima/Services/Notch/NotchPlaybackCommand.swift \
    -o "build/$NOW_PLAYING_ADAPTER"

echo "▸ Generating app icon…"
# Use the same pinned SDK as the app build: the default MacOSX.sdk may be 27,
# whose Command Line Tools copy is missing Foundation headers MakeIcon needs.
swift -sdk "$SDK" Tools/MakeIcon.swift build/AppIcon.iconset
xattr -c -r build/AppIcon.iconset build/AppIcon.icns build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png 2>/dev/null || true
ACTOOL_BIN="$(xcrun --find actool 2>/dev/null || true)"
ICON_TMP="$(mktemp -d)"
ADAPTIVE_SKIP=""
if [[ -z "$ACTOOL_BIN" ]]; then
    ADAPTIVE_SKIP="actool not found (adaptive icons need Xcode 26+)"
else
    echo "▸ Compiling adaptive icon catalog…"
    # actool crashes on File Provider-synced paths, so compile a local copy.
    ditto "Resources/Brand/AppIcon.icon" "$ICON_TMP/AppIcon.icon"
    # Xcode 27 beta actool requires the --compile target directory to already exist.
    mkdir -p "$ICON_TMP/catalog"
    if "$ACTOOL_BIN" "$ICON_TMP/AppIcon.icon" \
            --compile "$ICON_TMP/catalog" \
            --app-icon AppIcon \
            --platform macosx \
            --target-device mac \
            --minimum-deployment-target 26.0 \
            --enable-on-demand-resources NO \
            --output-partial-info-plist "$ICON_TMP/partial-info.plist" \
            >"$ICON_TMP/actool.log" 2>&1 && [[ -s "$ICON_TMP/catalog/Assets.car" ]]; then
        mv "$ICON_TMP/catalog/Assets.car" build/Assets.car
    else
        ADAPTIVE_SKIP="actool could not compile the catalog"
    fi
fi
if [[ -n "$ADAPTIVE_SKIP" ]]; then
    cp "$ICON_TMP/actool.log" build/actool-failure.log 2>/dev/null || true
    echo "  adaptive icon skipped: $ADAPTIVE_SKIP (Dock falls back to AppIcon.icns)"
fi
echo "▸ Assembling and signing bundle…"
STAGE_TMP="$(mktemp -d)"
STAGE="$STAGE_TMP/$APP_NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" \
    "$STAGE/Contents/Library/LaunchDaemons" "$STAGE/Contents/Library/LaunchServices"
cp "build/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
cp "build/$FAN_HELPER_ID" "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID"
mkdir -p "$STAGE/Contents/Frameworks"
cp "build/$NOW_PLAYING_ADAPTER" "$STAGE/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
cp Resources/now-playing.pl "$STAGE/Contents/Resources/now-playing.pl"
cp Resources/agent-prices.json "$STAGE/Contents/Resources/agent-prices.json"
cp Resources/de.jblab.ukishima.fan-control.plist \
    "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
FINDER_EXTENSION="$STAGE/Contents/PlugIns/UkishimaFinderNewFile.appex"
mkdir -p "$FINDER_EXTENSION/Contents/MacOS" "$FINDER_EXTENSION/Contents/Resources"
cp build/UkishimaFinderNewFile "$FINDER_EXTENSION/Contents/MacOS/"
cp Resources/FinderNewFileExtension/Info.plist "$FINDER_EXTENSION/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID.finder-new-file" "$FINDER_EXTENSION/Contents/Info.plist"
for lproj in Resources/FinderNewFileExtension/*.lproj(N); do
    cp -R "$lproj" "$FINDER_EXTENSION/Contents/Resources/"
done
cp -R Resources/FinderNewFileTemplates "$STAGE/Contents/Resources/"
[ -d Resources/Illustrations ] && cp -R Resources/Illustrations "$STAGE/Contents/Resources/"
# The blueprint widgets (clocks, weather) come with the app, so the dock has them without the internet.
mkdir -p "$STAGE/Contents/Resources/Blueprints"
for blueprint in Widgets/*/blueprint.json(N); do
    cp -R "${blueprint:h}" "$STAGE/Contents/Resources/Blueprints/"
done
cp CHANGELOG.md "$STAGE/Contents/Resources/CHANGELOG.md"
for lproj in Resources/*.lproj(N); do
    cp -R "$lproj" "$STAGE/Contents/Resources/"
done
if (( DEV )); then
    # A distinct identity so the Developer build installs and runs next to the
    # official app, with its own permissions, preferences and login item.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLName $APP_BUNDLE_ID.finder-new-file" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLSchemes:0 ukishima-dev-new-file" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE" "$STAGE/Contents/Info.plist"
    FAN_PLIST="$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
    /usr/libexec/PlistBuddy -c "Set :Label $FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Set :BundleProgram Contents/Library/LaunchServices/$FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :MachServices:de.jblab.ukishima.fan-control" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Add :MachServices:$FAN_HELPER_ID bool true" "$FAN_PLIST"
    # Stamp the source commit + build time so the running dev app shows (in About)
    # exactly which code it was compiled from. Lets you verify it matches HEAD before
    # testing, instead of unknowingly running a stale build. Dev-only; never shipped.
    SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    [[ -n "$(git status --porcelain 2>/dev/null)" ]] && SHA="$SHA-dirty"
    /usr/libexec/PlistBuddy -c "Add :UkishimaBuildCommit string '$SHA · $(date '+%Y-%m-%d %H:%M')'" "$STAGE/Contents/Info.plist"
    echo "  stamped dev build: $SHA"
fi
FAN_HELPER_VERSION="$(
    export LC_ALL=C
    /usr/bin/shasum -a 256 \
        "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID" \
        "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist" \
        | /usr/bin/awk '{print $1}' | /usr/bin/shasum -a 256 \
        | /usr/bin/awk '{print $1}'
)"
/usr/libexec/PlistBuddy -c "Add :UkishimaFanControlHelperVersion string '$FAN_HELPER_VERSION'" \
    "$STAGE/Contents/Info.plist"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
cp build/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
cp Sources/RecorderGIFCodec/vendor/cgif/LICENSE "$STAGE/Contents/Resources/cgif-LICENSE.txt"
cp build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png "$STAGE/Contents/Resources/"
if [[ -f build/Assets.car ]]; then
    cp build/Assets.car "$STAGE/Contents/Resources/Assets.car"
fi
if [[ -d Resources/Gifs ]]; then
    mkdir -p "$STAGE/Contents/Resources/Gifs"
    cp Resources/Gifs/*.gif "$STAGE/Contents/Resources/Gifs/"
fi
if ! cmp -s Resources/Gifs/highlights-notch.gif "$STAGE/Contents/Resources/Gifs/highlights-notch.gif"; then
    echo "Dynamic Island tour GIF is missing or differs from the bundled copy" >&2
    exit 1
fi
if [[ -d Resources/Images ]]; then
    mkdir -p "$STAGE/Contents/Resources/Images"
    cp Resources/Images/* "$STAGE/Contents/Resources/Images/"
fi
xattr -c -r "$STAGE" 2>/dev/null || true

# Signing, in order of preference:
#   1. Developer ID Application — the real, Apple-issued identity used for
#      notarized releases. Signed with the hardened runtime (required for
#      notarization), the app's entitlements and a secure timestamp. Gives a
#      stable, team-based designated requirement, so permissions persist across
#      updates AND Gatekeeper shows no "unverified developer" warning.
#   2. "Ukishima Utils Signing" — the legacy stable self-signed identity, kept
#      as a fallback so contributors without a Developer ID still get a constant
#      designated requirement across their local builds.
#   3. Ad-hoc — fresh clone with no identity at all.
DEVID="$(developer_id_identity)"
# Both builds use the same read-only domain for menu presentation; only
# the bundle identifier differs. File requests are authenticated separately.
cp "$ENTITLEMENTS" "$STAGE/Contents/Resources/Signing.entitlements"
FINDER_MENU_ENTITLEMENTS="$FINDER_EXTENSION/Contents/Resources/Signing.entitlements"
cp Resources/FinderNewFileExtension/Entitlements.plist "$FINDER_MENU_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.temporary-exception.shared-preference.read-only array' "$FINDER_MENU_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.security.temporary-exception.shared-preference.read-only:0 string $APP_BUNDLE_ID.finder-new-file-menu" "$FINDER_MENU_ENTITLEMENTS"
codesign_app() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        sign_finder_new_file_extension "$target" "$DEVID" 1
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$target/Contents/Resources/Signing.entitlements" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        sign_finder_new_file_extension "$target" "$LEGACY_IDENTITY"
        codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$target"
    else
        sign_finder_new_file_extension "$target" -
        codesign --force --strip-disallowed-xattrs --sign - "$target"
    fi
}

codesign_fan_helper() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$FAN_HELPER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" --sign - "$target"
    fi
}

codesign_now_playing_adapter() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$target"
    fi
}

sign_bundle() {
    local bundle="$1"
    local executable="$bundle/Contents/MacOS/$EXECUTABLE"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"

    if [[ -n "$DEVID" ]]; then
        echo "  signing with Developer ID (hardened runtime): $DEVID"
    elif legacy_identity_installed; then
        echo "  signing with legacy self-signed identity: $LEGACY_IDENTITY"
    else
        echo "  signing ad-hoc (no identity installed — run Tools/setup-signing.sh)"
    fi
    [[ -f "$helper" ]] && codesign_fan_helper "$helper"
    [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
    codesign_app "$bundle"

    # If local filesystem metadata invalidates the first signature, sign once
    # more. The installed Developer bundle is signed again after the final copy.
    if ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        echo "  re-signing after filesystem metadata settled"
        xattr -c -r "$bundle" 2>/dev/null || true
        [[ -f "$helper" ]] && codesign_fan_helper "$helper"
        [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
        codesign_app "$bundle"
    fi
    [[ -f "$executable" ]] && codesign --verify --strict "$executable"
    [[ -f "$helper" ]] && codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && codesign --verify --strict "$adapter"
    codesign --verify --deep --strict "$bundle"
}

sign_installed_bundle() {
    local bundle="$1"
    wait_for_install_metadata "$bundle"
    sign_bundle "$bundle"
}

sign_bundle "$STAGE"

process_is_running() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pgrep -f "/Contents/MacOS/$proc" >/dev/null 2>&1
    else
        pgrep -x "$proc" >/dev/null 2>&1
    fi
}

stop_process() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pkill -f "/Contents/MacOS/$proc" 2>/dev/null || true
    else
        pkill -x "$proc" 2>/dev/null || true
    fi
    for _ in {1..50}; do
        if ! process_is_running "$proc"; then
            return 0
        fi
        sleep 0.1
    done
    echo "✗ $proc is still running — quit it and retry" >&2
    return 1
}

wait_for_install_metadata() {
    local bundle="$1"
    local missing
    for _ in {1..50}; do
        missing=0
        while IFS= read -r file; do
            if ! xattr -p com.apple.provenance "$file" >/dev/null 2>&1; then
                missing=1
                break
            fi
        done < <(find "$bundle/Contents" -type f ! -path "*/_CodeSignature/*")
        if (( missing == 0 )); then
            return 0
        fi
        sleep 0.1
    done
}

# Installed development builds only need the copy in /Applications. Retaining
# another app in each checkout pollutes application search with stale builds.
if (( DEV )); then
    for old_bundle in "build/stage/$APP_NAME.app" "build/stage.noindex/$APP_NAME.app"; do
        if [[ -d "$old_bundle" ]]; then
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
                -u "$PWD/$old_bundle" >/dev/null 2>&1 || true
            rm -rf "$old_bundle"
        fi
    done
fi

if (( !DEV || !INSTALL )); then
    STAGE_DIRECTORY="build/stage"
    (( DEV )) && STAGE_DIRECTORY="build/stage.noindex"
    mkdir -p "$STAGE_DIRECTORY"
    BUILD_STAGE="$STAGE_DIRECTORY/$APP_NAME.app"
    rm -rf "$BUILD_STAGE"
    ditto --noextattr --noqtn "$STAGE" "$BUILD_STAGE"
    xattr -c -r "$BUILD_STAGE" 2>/dev/null || true
    if ! codesign --verify --deep --strict "$BUILD_STAGE" >/dev/null 2>&1; then
        if xattr -lr "$BUILD_STAGE" 2>/dev/null | grep -Eq 'com\.apple\.(FinderInfo|ResourceFork|provenance|fileprovider)'; then
            echo "  staging copy has local filesystem metadata; temp bundle was verified"
        else
            codesign --verify --deep --strict "$BUILD_STAGE"
        fi
    fi
    echo "✓ Bundle ready: $BUILD_STAGE"
fi

if (( INSTALL )); then
    echo "▸ Installing into /Applications…"
    stop_process "$EXECUTABLE"
    # Only an official install replaces the pre-rename official apps. The
    # Developer variant must coexist with them just as it does with Ukishima.
    if (( ! DEV )); then
        for legacy in; do
            name="${legacy%%:*}"; proc="${legacy##*:}"
            if [[ -d "/Applications/$name.app" ]]; then
                stop_process "$proc"
                rm -rf "/Applications/$name.app"
                echo "  (legacy $name.app removed)"
            fi
        done
    fi
    INSTALL_DEST="/Applications/$APP_NAME.app"
    rm -rf "$INSTALL_DEST"
    ditto --noextattr --noqtn "$STAGE" "$INSTALL_DEST"
    sign_installed_bundle "$INSTALL_DEST"
    echo "✓ Installed: $INSTALL_DEST"
fi

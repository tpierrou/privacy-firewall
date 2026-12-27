#!/usr/bin/env bash
# Build/package only. Never installs, activates, uploads, or weakens macOS policy.
set -euo pipefail
umask 077

: "${PF_SIGN_IDENTITY:?Set PF_SIGN_IDENTITY to your signing identity or certificate fingerprint}"
: "${PF_TEAM_ID:?Set PF_TEAM_ID to your ten-character Apple team ID}"
: "${PF_HOST_PROFILE:?Set PF_HOST_PROFILE to the host provisioning profile path}"
: "${PF_OBSERVER_PROFILE:?Set PF_OBSERVER_PROFILE to the extension provisioning profile path}"
[[ "$PF_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo 'Invalid team ID.' >&2; exit 2; }
[[ -f "$PF_HOST_PROFILE" && -f "$PF_OBSERVER_PROFILE" ]] || { echo 'Profiles must exist.' >&2; exit 2; }

task_signing_fingerprint="$(security find-identity -v -p codesigning | awk -F '"' -v identity="$PF_SIGN_IDENTITY" '
  $2 ~ /^Developer ID Application: / {
    split($1, fields, " ")
    if ($2 == identity || toupper(fields[2]) == toupper(identity)) print toupper(fields[2])
  }
')"
[[ "$task_signing_fingerprint" =~ ^[A-F0-9]{40}$ ]] || {
  echo 'Set PF_SIGN_IDENTITY to the fingerprint or exact name of one valid Developer ID Application identity.' >&2
  exit 2
}

task_root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
task_host_id='com.privacyfirewall.privacyFirewall.macOS'
task_observer_id="$task_host_id.Observer"
task_app_group="$PF_TEAM_ID.$task_host_id"
task_mach_service="$task_app_group.Observer"
task_resources="$task_root/native/macos/NetworkObserver/Resources"
task_lists="$task_root/build/blocklists"
[[ -s "$task_lists/rules.pfl" && -s "$task_lists/public.key" && -s "$task_lists/Sources/manifest.json" ]] || {
  echo 'Prepare signed rules first. See docs/blocklists.md.' >&2; exit 2;
}
task_temp="$(mktemp -d)"
cleanup() {
  rm -f "$task_temp/host.plist" "$task_temp/observer.plist" "$task_temp/host.entitlements" "$task_temp/observer.entitlements"
  rmdir "$task_temp"
}
trap cleanup EXIT

security cms -D -i "$PF_HOST_PROFILE" -o "$task_temp/host.plist"
security cms -D -i "$PF_OBSERVER_PROFILE" -o "$task_temp/observer.plist"

profile_authorizes_signer() {
  local profile="$1" index=0 encoded fingerprint
  while encoded="$(plutil -extract "DeveloperCertificates.$index" raw -o - "$profile" 2>/dev/null)"; do
    fingerprint="$(printf '%s' "$encoded" | base64 -D | shasum -a 1 | awk '{print toupper($1)}')"
    [[ "$fingerprint" == "$task_signing_fingerprint" ]] && return 0
    index=$((index + 1))
  done
  return 1
}

validate_profile() {
  local profile="$1" identifier="$2"
  local team app_id extension_types
  team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$profile")"
  app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$profile")"
  extension_types="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.networking.networkextension' "$profile")"
  [[ "$team" == "$PF_TEAM_ID" && "$app_id" == "$PF_TEAM_ID.$identifier" ]] || {
    echo 'Profile team or explicit application identifier does not match this build.' >&2; exit 2;
  }
  [[ "$extension_types" == *content-filter-provider-systemextension* ]] || {
    echo 'Profile lacks the system-extension content-filter entitlement.' >&2; exit 2;
  }
  [[ "$extension_types" == *dns-proxy-systemextension* ]] || {
    echo 'Profile lacks the system-extension DNS proxy entitlement.' >&2; exit 2;
  }
  if ! profile_authorizes_signer "$profile"; then
    printf 'Profile for %s does not authorize Developer ID Application certificate %s. Regenerate that profile with this certificate selected.\n' \
      "$identifier" "$task_signing_fingerprint" >&2
    exit 2
  fi
}
validate_profile "$task_temp/host.plist" "$task_host_id"
validate_profile "$task_temp/observer.plist" "$task_observer_id"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.system-extension.install' "$task_temp/host.plist")" == true ]] || {
  echo 'Host profile lacks system-extension installation permission.' >&2; exit 2;
}

cd "$task_root"
swift scripts/sign_blocklists.swift --verify
flutter --suppress-analytics build macos --release
mkdir -p "$task_root/build"
task_output="$(mktemp -d "$task_root/build/observer-build.XXXXXX")"
task_app="$task_output/Privacy Firewall.app"
ditto "$task_root/build/macos/Build/Products/Release/privacy_firewall.app" "$task_app"
task_extension="$task_app/Contents/Library/SystemExtensions/$task_observer_id.systemextension"
mkdir -p "$task_extension/Contents/MacOS"
# The build directory is private, but the installed extension must be runnable
# by macOS services regardless of the packaging user's umask.
chmod 755 "$task_app/Contents/Library" "$task_app/Contents/Library/SystemExtensions" \
  "$task_extension" "$task_extension/Contents" "$task_extension/Contents/MacOS"
task_host_executable="$(plutil -extract CFBundleExecutable raw -o - "$task_app/Contents/Info.plist")"
read -ra task_archs <<< "$(lipo -archs "$task_app/Contents/MacOS/$task_host_executable")"
task_slices=()
for task_arch in "${task_archs[@]}"; do
  swift build --package-path native/macos/NetworkObserver -c release --arch "$task_arch"
  task_bin="$(swift build --package-path native/macos/NetworkObserver -c release --arch "$task_arch" --show-bin-path)"
  task_slices+=("$task_bin/PrivacyFirewallObserver")
done
task_observer_binary="$task_extension/Contents/MacOS/PrivacyFirewallObserver"
lipo -create "${task_slices[@]}" -output "$task_observer_binary"
chmod 755 "$task_observer_binary"
lipo "$task_observer_binary" -verify_arch "${task_archs[@]}"
install -m 644 "$task_resources/Info.plist" "$task_extension/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :NetworkExtension:NEMachServiceName $task_mach_service" "$task_extension/Contents/Info.plist"
install -m 644 "$PF_HOST_PROFILE" "$task_app/Contents/embedded.provisionprofile"
install -m 644 "$PF_OBSERVER_PROFILE" "$task_extension/Contents/embedded.provisionprofile"

for task_component in host observer; do
  if [[ "$task_component" == host ]]; then task_id="$task_host_id"; task_source=Host; else task_id="$task_observer_id"; task_source=Observer; fi
  cp "$task_resources/$task_source.entitlements" "$task_temp/$task_component.entitlements"
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $PF_TEAM_ID.$task_id" "$task_temp/$task_component.entitlements"
  /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $PF_TEAM_ID" "$task_temp/$task_component.entitlements"
  # Network Extension validates the Mach service against this shared prefix.
  /usr/libexec/PlistBuddy -c 'Add :com.apple.security.application-groups array' "$task_temp/$task_component.entitlements"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups:0 string $task_app_group" "$task_temp/$task_component.entitlements"
done

# Keep the application license separate from the blocklist licenses.
install -m 644 "$task_root/LICENSE" "$task_root/NOTICE.md" "$task_app/Contents/Resources/"

# Ship the original GPL inputs, compiler and notices alongside the derived index.
mkdir -p "$task_app/Contents/Resources/Blocklists" "$task_extension/Contents/Resources"
chmod 755 "$task_extension/Contents/Resources" "$task_app/Contents/Resources/Blocklists"
install -m 644 "$task_lists/public.key" "$task_extension/Contents/Resources/public.key"
for task_file in public.key rules.pfl; do
  install -m 644 "$task_lists/$task_file" "$task_app/Contents/Resources/Blocklists/$task_file"
done
task_sources="$task_app/Contents/Resources/Blocklists/Sources"
mkdir -p "$task_sources"
chmod 755 "$task_sources"
for task_file in pro adguard HaGeZi-LICENSE AdGuard-LICENSE manifest.json NOTICE.txt compile_blocklists.py; do
  install -m 644 "$task_lists/Sources/$task_file" "$task_sources/$task_file"
done
if [[ -n "${PF_LIST_UPDATE_URL:-}" ]]; then
  [[ "$PF_LIST_UPDATE_URL" =~ ^https://[a-zA-Z0-9.-]+/[-a-zA-Z0-9_./]+$ ]] || {
    echo "Use a public HTTPS file URL without credentials or query parameters." >&2; exit 2;
  }
  printf '%s' "$PF_LIST_UPDATE_URL" > "$task_app/Contents/Resources/Blocklists/update-url"
  chmod 644 "$task_app/Contents/Resources/Blocklists/update-url"
fi

# Sign inside-out with the SAME identity. Do not use --deep to sign unknown code.
for task_framework in "$task_app"/Contents/Frameworks/*.framework; do
  [[ -d "$task_framework" ]] || continue
  codesign --force --sign "$task_signing_fingerprint" --options runtime --timestamp "$task_framework"
done
codesign --force --sign "$task_signing_fingerprint" --options runtime --timestamp --entitlements "$task_temp/observer.entitlements" "$task_extension"
codesign --force --sign "$task_signing_fingerprint" --options runtime --timestamp --entitlements "$task_temp/host.entitlements" "$task_app"
codesign --verify --strict "$task_extension"
codesign --verify --deep --strict "$task_app"
printf 'Packaged local observer build: %s\n' "$task_app"
printf '%s\n' 'Not notarized or installed. Review the setup guide before copying to /Applications and granting macOS approval.'

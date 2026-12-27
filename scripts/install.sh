#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
app="$HOME/Applications/Bloodcast.app"
cert="$HOME/Library/Application Support/Bloodcast/signing.pem"
launch=false
if [[ "${1-}" == --launch ]]; then launch=true; fi

# Keep the original marker so existing managed installs can be upgraded in place.
marker=dev.bloodcast.dotfiles
revision=dev.bloodcast.revision
if [[ -e "$app" || -L "$app" ]]; then
  if [[ -L "$app" ]] || ! installed=$(xattr -p "$marker" "$app"); then
    echo "Move the unmanaged $app aside before installing Bloodcast." >&2
    exit 1
  fi
fi

# Standalone installs use a committed Git snapshot. Package managers can
# provide an immutable source tree and its revision instead.
compiler=$(command -v blood) || { echo "Install Blood and put it on PATH." >&2; exit 1; }
if [[ -n "${BLOODCAST_REVISION:-}" ]]; then
  rev=$BLOODCAST_REVISION
  source_id=$root
else
  rev=$(git -C "$root" rev-parse --verify HEAD)
  source_id="$rev $(blood --version)"
fi
signing=adhoc
if [[ -e "$cert" || -L "$cert" ]]; then signing=$(shasum -a 256 < "$cert"); fi
inputs="$source_id ${compiler%/*} $signing"
if [[ "${installed-}" == "$inputs" ]] && codesign --verify --strict "$app"; then
  if [[ "$(xattr -p "$revision" "$app" 2>/dev/null || true)" != "$rev" ]]; then
    xattr -w "$revision" "$rev" "$app"
  fi
  if $launch; then "$root/bin/bloodcast" stable; fi
  exit 0
fi

mkdir -p "$HOME/Applications"
work=$(mktemp -d "$HOME/Applications/.bloodcast.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
if [[ -n "${BLOODCAST_REVISION:-}" ]]; then
  cp -R "$root/." .
  chmod -R u+w .
else
  git -C "$root" archive "$rev" | tar -xf -
fi
make app
xattr -w "$marker" "$inputs" build/Bloodcast.app
xattr -w "$revision" "$rev" build/Bloodcast.app

# Finish building and signing before interrupting a running session.
if $launch; then
  "$root/bin/bloodcast" quit
elif pgrep -f "^$app/Contents/MacOS/Bloodcast" >/dev/null; then
  echo "Quit Bloodcast or run bloodcast update first." >&2
  exit 1
fi
if [[ -d "$app" ]]; then mv "$app" previous.app; fi
if ! mv build/Bloodcast.app "$app"; then
  if [[ -d previous.app ]] && ! mv previous.app "$app"; then
    trap - EXIT
    echo "Previous installation preserved at $work/previous.app" >&2
  fi
  exit 1
fi
if $launch; then open "$app"; fi

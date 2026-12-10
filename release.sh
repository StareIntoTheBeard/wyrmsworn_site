#!/bin/bash
# Release The Ember of Ysmeir: build the signed, notarized Mac app, upload it to GitHub Releases, and update the
# update feeds (appcast/*.xml) that installed copies read about once a day. Pushes both site remotes.
#
#   bash release.sh                    # stable: Mac build -> stable feed and the site's Download button, then
#                                      #   a dev build of the same version -> dev feed (NO_DEV=1 skips it)
#   bash release.sh dev                # dev: Mac build -> dev feed only (copies built with --channel dev)
#   LINUX=path/to.tar.gz bash release.sh [dev]   # also publish a Linux build (made on Linux: ./sm package --os linux
#                                                # [--channel dev]); it must carry the same version/build
#   ZIP=path/to-mac.zip bash release.sh [dev]    # publish an already-built Mac zip instead of building one
#   bash release.sh dmg                # just remake the site's Mac download (builds/*-mac.dmg) from the latest stable zip
#                                      #   and push it; a stable release does this too. The in-app updater keeps using the zip.
#
# Before releasing, raise "version" and "build" in game.updates in game.ir.json. The build number must go up
# every release, across both channels: it's what installed copies compare.
# Needs: the Developer ID certificate and the spritemare-notary profile (see engine/docs/CONSOLES.md), the
# "polycule" Sparkle key in the login keychain (backed up in 1Password), and gh logged in.
set -euo pipefail
cd "$(dirname "$0")"
SITE="$PWD"
NAME=TheEmberofYsmeir

make_dmg() {   # make_dmg <mac.zip> <out.dmg>: the signed, notarized app beside an Applications shortcut, on a background
  local zip=$1 out=$2 t id app py="$HOME/.cache/dmgbuild-venv/bin"
  if [ ! -x "$py/dmgbuild" ]; then python3 -m venv "$HOME/.cache/dmgbuild-venv" && "$py/pip" install -q dmgbuild pillow; fi
  [ -f "$SITE/dmg/background@2x.png" ] || "$py/python" "$SITE/dmg/make_background.py"
  t=$(mktemp -d)
  ditto -x -k "$zip" "$t/src"
  app=$(echo "$t"/src/*.app)
  rm -f "$out"
  "$py/dmgbuild" -s "$SITE/dmg/settings.py" -D app="$app" -D dmg_dir="$SITE/dmg" "The Ember of Ysmeir" "$out"
  id="${SM_MAC_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)}"
  codesign --force --sign "$id" --timestamp "$out"
  xcrun notarytool submit "$out" --keychain-profile spritemare-notary --wait >/dev/null
  xcrun stapler staple "$out" >/dev/null
  rm -rf "$t"
}

if [ "${1:-}" = dmg ]; then
  make_dmg "${ZIP:-$SITE/builds/$NAME-mac.zip}" "$SITE/builds/$NAME-mac.dmg"
  git -C "$SITE" rm -q --cached -f builds/$NAME-mac.zip 2>/dev/null || true; rm -f "$SITE/builds/$NAME-mac.zip"
  git -C "$SITE" add builds/$NAME-mac.dmg index.html release.sh dmg
  git -C "$SITE" commit -q -m "Mac download is a disk image with an Applications shortcut" || true
  git -C "$SITE" push -q origin main; git -C "$SITE" push -q polycule main
  echo "==> pushed builds/$NAME-mac.dmg"; exit 0
fi
CHANNEL="${1:-stable}"
GAME="${GAME:-$HOME/Projects/wyrmsworn}"
REPO="${REPO:-polycule-games/get-wyrmsworn}"
SPARKLE="${SPARKLE:-$HOME/Library/Caches/Spritemare/Sparkle-2.10.1}"
FEED=ysmeir
case "$CHANNEL" in stable) SUFFIX="" ;; dev) SUFFIX="-dev" ;; *) echo "channel: stable or dev" >&2; exit 2 ;; esac

ver=$(python3 -c "import json;print(json.load(open('$GAME/game.ir.json'))['game']['updates']['version'])")
build=$(python3 -c "import json;print(json.load(open('$GAME/game.ir.json'))['game']['updates']['build'])")
echo "==> The Ember of Ysmeir $ver (build $build), $CHANNEL channel"
shown="$ver"; [ "$CHANNEL" = dev ] && shown="$ver (dev)"     # matches the dev app's own version string

if [ -z "${ZIP:-}" ]; then
  ( cd "$GAME" && ./sm package --os mac --notarize --channel "$CHANNEL" -q >/dev/null )
  ZIP="$GAME/build/dist/mac/$NAME-mac$SUFFIX.zip"
fi
[ -f "$ZIP" ] || { echo "no Mac zip at $ZIP" >&2; exit 1; }
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT          # release assets carry their proper names
cp "$ZIP" "$STAGE/$NAME-mac$SUFFIX.zip"; ZIP="$STAGE/$NAME-mac$SUFFIX.zip"
if [ -n "${LINUX:-}" ]; then cp "$LINUX" "$STAGE/$NAME-linux$SUFFIX.tar.gz"; LINUX="$STAGE/$NAME-linux$SUFFIX.tar.gz"; fi

tag="v$ver-b$build$SUFFIX"
assets=("$ZIP")
[ -n "${LINUX:-}" ] && assets+=("$LINUX")
if gh release view "$tag" -R "$REPO" >/dev/null 2>&1; then
  gh release upload "$tag" "${assets[@]}" --clobber -R "$REPO"
else
  pre=(); [ "$CHANNEL" = dev ] && pre=(--prerelease)
  gh release create "$tag" "${assets[@]}" -R "$REPO" --title "The Ember of Ysmeir $ver ($CHANNEL, build $build)" \
    --notes "The Ember of Ysmeir $ver, build $build ($CHANNEL channel)." ${pre[@]+"${pre[@]}"}
fi

feed() {  # feed <file> <os> <archive>: a one-item Sparkle appcast pointing at the release asset
  local out=$1 os=$2 file=$3 sig url min=""
  sig=$("$SPARKLE/bin/sign_update" --account polycule "$file")      # sparkle:edSignature="..." length="..."
  url="https://github.com/$REPO/releases/download/$tag/$(basename "$file")"
  [ "$os" = mac ] && min="
      <sparkle:minimumSystemVersion>10.13</sparkle:minimumSystemVersion>"
  mkdir -p "$SITE/appcast"
  cat > "$SITE/appcast/$out" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>The Ember of Ysmeir ($os, $CHANNEL)</title>
    <item>
      <title>Version $shown</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$shown</sparkle:shortVersionString>$min
      <enclosure url="$url" type="application/octet-stream" $sig/>
    </item>
  </channel>
</rss>
XML
  echo "    appcast/$out -> $url"
}

# each channel's feed serves that channel's build (a dev copy must get a dev build, or it would quietly turn
# stable); a stable release then also publishes a dev build of the same version, so dev copies never fall behind
feeds=("$FEED-mac$SUFFIX.xml")
for f in "${feeds[@]}"; do feed "$f" mac "$ZIP"; done
if [ -n "${LINUX:-}" ]; then
  for f in "${feeds[@]}"; do feed "${f/-mac/-linux}" linux "$LINUX"; done
fi

cd "$SITE"
if [ "$CHANNEL" = stable ]; then                 # the site's Download buttons serve the stable builds
  make_dmg "$ZIP" "builds/$NAME-mac.dmg"; git rm -q --cached -f "builds/$NAME-mac.zip" 2>/dev/null || true; rm -f "builds/$NAME-mac.zip"
  [ -n "${LINUX:-}" ] && cp "$LINUX" "builds/$NAME-linux.tar.gz"
fi
git add appcast builds/*.dmg builds/*.tar.gz release.sh dmg
git commit -q -m "The Ember of Ysmeir $ver (build $build), $CHANNEL" || true
git push -q origin main
git push -q polycule main
echo "==> released $tag; pushed origin and polycule"
if [ "$CHANNEL" = stable ] && [ -z "${NO_DEV:-}" ]; then          # DEV_ZIP / DEV_LINUX: prebuilt dev archives
  ZIP="${DEV_ZIP:-}" LINUX="${DEV_LINUX:-}" bash "$SITE/release.sh" dev
fi

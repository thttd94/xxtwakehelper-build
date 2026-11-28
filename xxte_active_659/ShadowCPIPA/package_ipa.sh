#!/bin/sh
set -e
APP_PATH="${1:-.theos/obj/debug/ShadowCP.app}"
if [ ! -d "$APP_PATH" ]; then
  echo "App not found: $APP_PATH" >&2
  exit 1
fi
rm -rf Payload ShadowCP.ipa
mkdir -p Payload
cp -R "$APP_PATH" Payload/ShadowCP.app
cp -f Info.plist Payload/ShadowCP.app/Info.plist
for icon in Icon*.png; do
  [ -f "$icon" ] && cp -f "$icon" Payload/ShadowCP.app/
done
if [ ! -f Payload/ShadowCP.app/ShadowCP ]; then
  FOUND="$(find Payload/ShadowCP.app -maxdepth 1 -type f -perm +111 2>/dev/null | head -n 1 || true)"
  if [ -n "$FOUND" ]; then cp -f "$FOUND" Payload/ShadowCP.app/ShadowCP; fi
fi
if [ ! -f Payload/ShadowCP.app/Info.plist ]; then echo "Missing app Info.plist" >&2; exit 1; fi
if [ ! -f Payload/ShadowCP.app/ShadowCP ]; then
  echo "Missing app executable" >&2
  find Payload/ShadowCP.app -maxdepth 2 -type f -print >&2
  exit 1
fi
zip -qry ShadowCP.ipa Payload
rm -rf Payload
echo "Wrote ShadowCP.ipa"

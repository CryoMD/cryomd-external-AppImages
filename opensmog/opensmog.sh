#!/usr/bin/env bash
set -euo pipefail

: "${ARCH:?ARCH must be set to x86_64 or aarch64}"

RPM_URL="https://github.com/CryoMD/cryomd-external-rpms/releases/download/continuous/opensmog-1.0.0-1.el9.${ARCH}.rpm"
FINAL_APPIMAGE="$PWD/opensmog-${ARCH}.AppImage"

dnf install -y "${OPENSMOG_RPM:-$RPM_URL}" ImageMagick fuse

BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT
cd "$BUILD_DIR"

APPDIR="$BUILD_DIR/opensmog.AppDir"
OPENSMOG_DIR="$APPDIR/usr/libexec/opensmog"

install -d \
  "$APPDIR/usr/bin" \
  "$APPDIR/usr/libexec" \
  "$APPDIR/usr/share/applications" \
  "$APPDIR/usr/share/icons/hicolor/256x256/apps"

cp -a /usr/libexec/opensmog "$APPDIR/usr/libexec/"
ln -s ../libexec/opensmog/opensmog "$APPDIR/usr/bin/opensmog"

test -x "$APPDIR/usr/bin/opensmog"
test -f "$OPENSMOG_DIR/openmm_plugins/libOpenMMCPU.so"

PLUGIN_DEPENDENCIES="$(
  LD_LIBRARY_PATH="$OPENSMOG_DIR:${LD_LIBRARY_PATH:-}" \
    ldd "$OPENSMOG_DIR/openmm_plugins/libOpenMMCPU.so"
)"
if [[ "$PLUGIN_DEPENDENCIES" == *"not found"* ]]; then
  printf '%s\n' "$PLUGIN_DEPENDENCIES" >&2
  exit 1
fi

cat > "$APPDIR/AppRun" <<'EOF'
#!/usr/bin/env bash
set -e

APPDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OPENSMOG_DIR="$APPDIR/usr/libexec/opensmog"
export OPENMM_PLUGIN_DIR="$OPENSMOG_DIR/openmm_plugins"
export LD_LIBRARY_PATH="$OPENSMOG_DIR:${LD_LIBRARY_PATH:-}"

exec "$APPDIR/usr/bin/opensmog" "$@"
EOF
chmod +x "$APPDIR/AppRun"

cat > "$APPDIR/usr/share/applications/opensmog.desktop" <<'EOF'
[Desktop Entry]
Name=OpenSMOG
Exec=AppRun
Icon=opensmog
Type=Application
Categories=Science;
Terminal=true
Comment=Convert SMOG 2 models to OpenMM systems.
EOF

convert -size 256x256 canvas:gray \
  "$APPDIR/usr/share/icons/hicolor/256x256/apps/opensmog.png"

"$APPDIR/AppRun" --help

curl -fL --retry 3 \
  "https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-${ARCH}.AppImage" \
  -o linuxdeploy.AppImage
chmod +x linuxdeploy.AppImage
./linuxdeploy.AppImage --appimage-extract >/dev/null
./squashfs-root/AppRun --appdir "$APPDIR" --output appimage

shopt -s nullglob
appimages=(*.AppImage)
for appimage in "${appimages[@]}"; do
  if [[ "$appimage" == linuxdeploy.AppImage ]]; then
    continue
  fi
  APPIMAGE_EXTRACT_AND_RUN=1 "./$appimage" --help
  mv "$appimage" "$FINAL_APPIMAGE"
  printf 'Built %s\n' "$FINAL_APPIMAGE"
  exit 0
done

printf 'ERROR: OpenSMOG AppImage was not generated\n' >&2
exit 1

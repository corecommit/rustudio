#!/bin/sh
# Usage: tools/linux/appimage.sh BINARY OUTPUT.AppImage
# Builds an AppImage from an already-built Linux executable; does not invoke
# Cargo. Needs appimagetool on PATH (or $APPIMAGETOOL), from
# https://github.com/AppImage/AppImageKit/releases (CI downloads it).
# Like the .tar.gz, no libraries are bundled: the host provides Vulkan/
# OpenGL, ALSA and udev.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$#" = 2 ] || { echo "usage: $0 BINARY OUTPUT.AppImage" >&2; exit 1; }
[ -x "$1" ] || { echo "not executable: $1" >&2; exit 1; }
tool=${APPIMAGETOOL:-appimagetool}
command -v "$tool" >/dev/null 2>&1 || [ -x "$tool" ] || {
    echo "appimagetool not found: set APPIMAGETOOL or put it on PATH" >&2; exit 1; }

case $(uname -m) in
    x86_64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) echo "unsupported machine: $(uname -m)" >&2; exit 1 ;;
esac

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT HUP INT TERM
appdir="$temp/Rustudio.AppDir"
mkdir -p "$appdir/usr/bin" "$appdir/usr/share/rustudio" \
    "$appdir/usr/share/applications" "$appdir/usr/share/icons/hicolor/scalable/apps"
install -m 755 "$1" "$appdir/usr/bin/rustudio"
install -m 644 "$repo/api-dump.json" "$appdir/usr/share/rustudio/api-dump.json"
[ ! -d "$repo/plugins" ] || cp -R "$repo/plugins" "$appdir/usr/share/rustudio/plugins"
install -m 644 "$repo/assets/linux/rustudio.desktop" "$appdir/usr/share/applications/rustudio.desktop"
install -m 644 "$repo/assets/linux/rustudio.desktop" "$appdir/rustudio.desktop"
for s in 16 24 32 48 64 128 256 512 1024; do
    install -D -m 644 "$repo/assets/icons/rustudio-$s.png" "$appdir/usr/share/icons/hicolor/${s}x${s}/apps/rustudio.png"
done
install -m 644 "$repo/assets/icons/rustudio.svg" "$appdir/usr/share/icons/hicolor/scalable/apps/rustudio.svg"
install -m 644 "$repo/assets/icons/rustudio-512.png" "$appdir/rustudio.png"
ln -s rustudio.png "$appdir/.DirIcon"

cat > "$appdir/AppRun" <<'EOF'
#!/bin/sh
here=$(dirname "$(readlink -f "$0")")
exec "$here/usr/bin/rustudio" "$@"
EOF
chmod 755 "$appdir/AppRun"

mkdir -p "$(dirname "$2")"
ARCH="$arch" "$tool" --no-appstream "$appdir" "$2"

#!/bin/sh
# Usage: tools/linux/pkg.sh BINARY OUTPUT.pkg.tar.zst
# Assembles a binary Arch Linux package (install with: pacman -U <file>)
# from an already-built Linux executable; does not invoke Cargo or makepkg.
# Needs tar, zstd, and python3 for .MTREE (skipped without it; pacman still
# installs the package). pkgver is the workspace version in Cargo.toml;
# bump pkgrel by hand for packaging-only changes.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$#" = 2 ] || { echo "usage: $0 BINARY OUTPUT.pkg.tar.zst" >&2; exit 1; }
[ -x "$1" ] || { echo "not executable: $1" >&2; exit 1; }
command -v zstd >/dev/null 2>&1 || { echo "zstd not found" >&2; exit 1; }

case $(uname -m) in
    x86_64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) echo "unsupported machine: $(uname -m)" >&2; exit 1 ;;
esac
version=$(sed -n 's/^version = "\(.*\)"/\1/p' "$repo/Cargo.toml" | head -n 1)
pkgrel=1
builddate=${SOURCE_DATE_EPOCH:-$(date +%s)}

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT HUP INT TERM
stage="$temp/pkg"
mkdir -p "$stage/usr/bin" "$stage/usr/share/rustudio" \
    "$stage/usr/share/applications" "$stage/usr/share/icons/hicolor/scalable/apps" \
    "$stage/usr/share/licenses/rustudio"
install -m 755 "$1" "$stage/usr/bin/rustudio"
install -m 644 "$repo/api-dump.json" "$stage/usr/share/rustudio/api-dump.json"
[ ! -d "$repo/plugins" ] || cp -R "$repo/plugins" "$stage/usr/share/rustudio/plugins"
install -m 644 "$repo/assets/linux/rustudio.desktop" "$stage/usr/share/applications/rustudio.desktop"
for s in 16 24 32 48 64 128 256 512 1024; do
    install -D -m 644 "$repo/assets/icons/rustudio-$s.png" "$stage/usr/share/icons/hicolor/${s}x${s}/apps/rustudio.png"
done
install -m 644 "$repo/assets/icons/rustudio.svg" "$stage/usr/share/icons/hicolor/scalable/apps/rustudio.svg"
install -m 644 "$repo/LICENSE" "$stage/usr/share/licenses/rustudio/LICENSE"

# Direct runtime libraries (nix/flake.nix runtimeLibs + the alsa/udev build
# inputs CI installs), in Arch package names.
cat > "$stage/.PKGINFO" <<EOF
pkgname = rustudio
pkgbase = rustudio
pkgver = $version-$pkgrel
pkgdesc = A native game editor for Roblox place and model files
url = https://github.com/rustudio-org/rustudio
builddate = $builddate
packager = rustudio contributors
size = $(du -sb "$stage/usr" | cut -f1)
arch = $arch
license = GPL-3.0-only
depend = gcc-libs
depend = alsa-lib
depend = systemd-libs
depend = wayland
depend = libxkbcommon
depend = libglvnd
depend = vulkan-icd-loader
depend = libx11
depend = libxcursor
depend = libxi
depend = libxrandr
EOF

if command -v python3 >/dev/null 2>&1; then
    python3 - "$stage" "$builddate" <<'PY'
import hashlib, os, stat, sys
root, epoch = sys.argv[1], sys.argv[2]
def digest(p, algo):
    h = hashlib.new(algo)
    with open(p, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()
lines = ['#mtree', f'/set type=file mode=644 uid=0 gid=0 time={epoch}']
paths = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames.sort()
    for name in dirnames + filenames:
        full = os.path.join(dirpath, name)
        rel = './' + os.path.relpath(full, root)
        paths.append((rel, full))
for rel, full in sorted(paths):
    mode = oct(stat.S_IMODE(os.lstat(full).st_mode))[2:]
    if os.path.isdir(full):
        lines.append(f'{rel} type=dir time={epoch} mode={mode} uid=0 gid=0')
    else:
        st = os.lstat(full)
        lines.append(f'{rel} type=file time={epoch} mode={mode} uid=0 gid=0 size={st.st_size} '
                     f'sha256digest={digest(full, "sha256")} md5digest={digest(full, "md5")}')
with open(os.path.join(root, '.MTREE'), 'w') as f:
    f.write('\n'.join(lines) + '\n')
PY
fi

files='.PKGINFO usr'
[ ! -f "$stage/.MTREE" ] || files='.PKGINFO .MTREE usr'
mkdir -p "$(dirname "$2")"
tar -c -I 'zstd -q' -f "$2" --sort=name --mtime="@$builddate" \
    --owner=0 --group=0 --numeric-owner -C "$stage" $files

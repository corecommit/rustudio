import os, pathlib, subprocess, sys, tempfile
archive = pathlib.Path(sys.argv[1])
repo = pathlib.Path(__file__).resolve().parents[2]
root = pathlib.Path(tempfile.mkdtemp(prefix='rustudio-pkg-'))
subprocess.run(['tar', '-I', 'zstd', '-xf', str(archive), '-C', str(root)], check=True)
pkginfo = (root / '.PKGINFO').read_text()
assert 'pkgname = rustudio\n' in pkginfo and 'license = GPL-3.0-only\n' in pkginfo
assert 'arch = x86_64\n' in pkginfo or 'arch = aarch64\n' in pkginfo
assert 'depend = alsa-lib\n' in pkginfo and 'depend = vulkan-icd-loader\n' in pkginfo
binary = root / 'usr/bin/rustudio'
assert binary.is_file() and os.access(binary, os.X_OK)
for size in [16, 24, 32, 48, 64, 128, 256, 512]:
    assert (root / f'usr/share/icons/hicolor/{size}x{size}/apps/rustudio.png').is_file()
assert (root / 'usr/share/icons/hicolor/scalable/apps/rustudio.svg').is_file()
assert (root / 'usr/share/licenses/rustudio/LICENSE').read_bytes() == (repo / 'LICENSE').read_bytes()
assert (root / 'usr/share/rustudio/api-dump.json').read_bytes() == (repo / 'api-dump.json').read_bytes()
assert (root / 'usr/share/rustudio/plugins/9SliceEditor/init.server.luau').is_file()
assert 'Icon=rustudio' in (root / 'usr/share/applications/rustudio.desktop').read_text()
if (root / '.MTREE').exists():
    mtree = (root / '.MTREE').read_text()
    assert './usr/bin/rustudio type=file' in mtree and 'sha256digest=' in mtree
home = root / 'clean home'; home.mkdir()
env = dict(os.environ, HOME=str(home), PATH='/usr/bin:/bin',
           XDG_DATA_HOME=str(home / '.local/share'), XDG_CONFIG_HOME=str(home / '.config'),
           XDG_CACHE_HOME=str(home / '.cache'))
result = subprocess.run([str(binary), '--api-coverage', str(root / 'coverage.json')],
                        env=env, cwd='/tmp', capture_output=True, text=True, timeout=60)
print('API coverage exit:', result.returncode, result.stderr[-1000:]); assert result.returncode == 0
assert (root / 'coverage.json').stat().st_size > 0
print('PASS: pkg.tar.zst layout, .PKGINFO, icons, licence, API coverage', archive)

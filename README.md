# pillow-rosetta-fix

Fix for Pillow failing to load on macOS when running Python under Rosetta 2 (x86_64 on Apple Silicon).

## The Problem

On macOS Ventura (13) and later, importing Pillow crashes with:

```
ImportError: dlopen(.../PIL/_imaging.so, 0x0002):
  Library not loaded: @loader_path/.dylibs/libopenjp2.2.1.0.dylib
  Reason: ... library load denied by system policy
```

This affects any **x86_64 Python** running under **Rosetta 2** on Apple Silicon Macs. The most common case is Python 2.7 (never released for arm64), but it also hits x86_64 Python 3 installations and conda environments.

> **Odoo / OpenERP users:** If you see `NameError: global name 'config' is not defined` from `bin/upgrade_odoo` or `bin/start_odoo`, this is the same issue. The real error is buried in the import chain.

### Why It Happens

Pillow's PyPI wheels bundle native `.dylib` files that are **completely unsigned**. macOS Ventura+ enforces code signing for all loaded libraries, and the policy is stricter under Rosetta than for native arm64 processes.

The usual advice doesn't work:
- **Ad-hoc signing** (`codesign --sign -`) --- rejected by Rosetta system policy
- **Removing quarantine** (`xattr -d com.apple.quarantine`) --- not a quarantine issue
- **Reinstalling the wheel** --- downloads the same unsigned binaries

### The Fix

Build Pillow from source so `_imaging.so` links against Homebrew's properly signed libraries instead of its own bundled unsigned copies. The catch: default Homebrew on Apple Silicon installs **arm64** libraries, but x86_64 Python can't use those. You need an x86_64 Homebrew at `/usr/local`.

## Quick Fix

```bash
git clone https://github.com/rogerdubar/pillow-rosetta-fix.git
cd pillow-rosetta-fix
bash fix-pillow.sh /path/to/your/python
```

The script checks prerequisites, builds Pillow from source with correct linking, and verifies the import.

## Prerequisites

**x86_64 Homebrew** (if you only have arm64 at `/opt/homebrew`):

```bash
arch -x86_64 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD.sh)"
```

**x86_64 image libraries:**

```bash
arch -x86_64 /usr/local/bin/brew install zlib jpeg libtiff freetype little-cms2
```

Both Homebrew installations coexist without conflict.

## Manual Fix

```bash
export X86_LIB=/usr/local/opt
export C_INCLUDE_PATH="$X86_LIB/zlib/include:$X86_LIB/jpeg/include:$X86_LIB/libtiff/include:$X86_LIB/freetype/include/freetype2:$X86_LIB/little-cms2/include"
export LIBRARY_PATH="$X86_LIB/zlib/lib:$X86_LIB/jpeg/lib:$X86_LIB/libtiff/lib:$X86_LIB/freetype/lib:$X86_LIB/little-cms2/lib"
export LDFLAGS="-L$X86_LIB/zlib/lib -L$X86_LIB/jpeg/lib -L$X86_LIB/libtiff/lib -L$X86_LIB/freetype/lib -L$X86_LIB/little-cms2/lib -ljpeg -ltiff -lfreetype -llcms2"
export CPPFLAGS="-I$X86_LIB/zlib/include -I$X86_LIB/jpeg/include -I$X86_LIB/libtiff/include -I$X86_LIB/freetype/include/freetype2 -I$X86_LIB/little-cms2/include"

pip install \
    --no-binary :all: \
    --no-cache-dir \
    --force-reinstall \
    --no-deps \
    --global-option="build_ext" \
    --global-option="--disable-jpeg2000" \
    --global-option="--disable-webp" \
    'Pillow==YOUR_VERSION'
```

| Flag | Why |
|---|---|
| `--no-binary :all:` | Force source build instead of the broken wheel |
| `--disable-jpeg2000` / `--disable-webp` | No x86_64 openjpeg/webp available; Pillow detects arm64 headers but can't link them |
| `-ljpeg -ltiff ...` in LDFLAGS | Pillow's setup.py sometimes detects headers without adding link flags |

## How It Works

**The wheel** bundles unsigned `.dylib` files that `_imaging.so` loads at runtime via `@loader_path`. macOS rejects them under Rosetta.

**The source build** links `_imaging.so` directly against Homebrew's signed libraries --- no bundled `.dylibs/` directory, no unsigned code, no policy violation.

**Architecture matters.** An x86_64 `.so` can't load arm64 libraries. If you try, you get `symbol not found in flat namespace` instead. The x86_64 Homebrew at `/usr/local` provides matching libraries.

## Troubleshooting

| Error | Cause | Fix |
|---|---|---|
| `symbol not found '_jpeg_resync_to_restart'` | Linked against arm64 libs | Use `/usr/local/opt/` not `/opt/homebrew/opt/` |
| `headers or library files could not be found for zlib` | Wrong include path | Set `C_INCLUDE_PATH` to x86_64 Homebrew paths |
| `RequiredDependencyException: jpeg` | Missing x86_64 jpeg | `arch -x86_64 /usr/local/bin/brew install jpeg` |
| Fix broke after pip install/upgrade | Pillow got overwritten | Re-run the fix script |

## Related Issues

- [python-pillow/Pillow#6862](https://github.com/python-pillow/Pillow/issues/6862) --- Pillow 9.4.0 load failure on macOS
- [python-pillow/Pillow#5143](https://github.com/python-pillow/Pillow/issues/5143) --- `_jpeg_resync_to_restart` on M1
- [python-pillow/Pillow#8558](https://github.com/python-pillow/Pillow/issues/8558) --- ImportError on macOS 15.1
- [python-pillow/Pillow#7906](https://github.com/python-pillow/Pillow/issues/7906) --- Bundled dylib failures
- [Apple Developer Forums](https://developer.apple.com/forums/thread/716918) --- Library load disallowed by system policy

## License

MIT --- see [LICENSE](LICENSE).

## Credits

Created by [Roger Dubar](https://github.com/rogerdubar), with research and implementation assistance from Claude (Anthropic).

With thanks to [Alphapet Ventures](https://alpha.pet).

#!/bin/bash
# fix-pillow.sh — Build Pillow from source for x86_64 Python on Apple Silicon
#
# Fixes "library load denied by system policy" errors caused by unsigned
# dylibs in Pillow's PyPI wheels when running under Rosetta 2.
#
# Usage:
#   bash fix-pillow.sh                          # uses 'python' from PATH
#   bash fix-pillow.sh /path/to/python          # specific interpreter
#   bash fix-pillow.sh /path/to/venv/bin/pip    # specific pip
#   PILLOW_VERSION=6.2.2 bash fix-pillow.sh     # specific Pillow version
#
# Prerequisites:
#   x86_64 Homebrew libraries:
#     arch -x86_64 /usr/local/bin/brew install zlib jpeg libtiff freetype little-cms2
#
# See README.md for full details.
#
set -euo pipefail

# --- Configuration ---

PILLOW_VERSION="${PILLOW_VERSION:-4.0.0}"
X86_LIB="${X86_LIB_BASE:-/usr/local/opt}"
REQUIRED_LIBS=(zlib jpeg libtiff freetype little-cms2)

# --- Resolve Python / pip ---

resolve_pip() {
    local target="${1:-}"

    # No argument — find python or pip on PATH
    if [ -z "$target" ]; then
        if command -v pip &>/dev/null; then
            PIP_CMD="pip"
        elif command -v python &>/dev/null; then
            PIP_CMD="python -m pip"
        else
            echo "ERROR: No python or pip found on PATH."
            echo "Usage: $0 /path/to/python"
            exit 1
        fi
        return
    fi

    # Argument is a pip binary
    if [[ "$(basename "$target")" == pip* ]]; then
        PIP_CMD="$target"
        return
    fi

    # Argument is a Python interpreter
    if [ -x "$target" ]; then
        PIP_CMD="$target -m pip"
        return
    fi

    echo "ERROR: '$target' is not an executable."
    exit 1
}

resolve_pip "${1:-}"

# Determine the Python interpreter for verification
if [[ "$PIP_CMD" == *" -m pip" ]]; then
    PYTHON_CMD="${PIP_CMD% -m pip}"
else
    # pip binary — find sibling python
    PIP_DIR="$(dirname "$(command -v "$PIP_CMD" 2>/dev/null || echo "$PIP_CMD")")"
    if [ -x "$PIP_DIR/python" ]; then
        PYTHON_CMD="$PIP_DIR/python"
    elif [ -x "$PIP_DIR/python2" ]; then
        PYTHON_CMD="$PIP_DIR/python2"
    elif [ -x "$PIP_DIR/python3" ]; then
        PYTHON_CMD="$PIP_DIR/python3"
    else
        PYTHON_CMD=""
    fi
fi

# --- Banner ---

echo "======================================"
echo "  pillow-rosetta-fix"
echo "======================================"
echo ""
echo "  Pillow version:  $PILLOW_VERSION"
echo "  pip:             $PIP_CMD"
[ -n "$PYTHON_CMD" ] && echo "  Python:          $PYTHON_CMD"
echo "  x86_64 libs:     $X86_LIB/"
echo ""

# --- Preflight Checks ---

echo "Running preflight checks..."
echo ""

# Check architecture
if [ -n "$PYTHON_CMD" ] && [ -x "$PYTHON_CMD" ]; then
    PYTHON_ARCH="$(file "$PYTHON_CMD" | grep -o 'x86_64\|arm64' | head -1)"
    if [ "$PYTHON_ARCH" = "arm64" ]; then
        echo "NOTE: Your Python is native arm64. You probably don't need this fix."
        echo "      This script is for x86_64 Python running under Rosetta 2."
        echo ""
        read -r -p "Continue anyway? [y/N] " yn
        case "$yn" in
            [Yy]*) ;;
            *) echo "Aborted."; exit 0 ;;
        esac
    elif [ "$PYTHON_ARCH" = "x86_64" ]; then
        echo "  [OK] Python architecture: x86_64 (Rosetta)"
    fi
fi

# Check x86_64 Homebrew
if [ ! -d "/usr/local/Cellar" ] && [ ! -d "/usr/local/opt" ]; then
    echo ""
    echo "  [FAIL] x86_64 Homebrew not found at /usr/local/"
    echo ""
    echo "  Install it with:"
    echo "    arch -x86_64 /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD.sh)\""
    echo ""
    exit 1
fi
echo "  [OK] x86_64 Homebrew found"

# Check required libraries
MISSING=()
for lib in "${REQUIRED_LIBS[@]}"; do
    if [ ! -d "$X86_LIB/$lib" ]; then
        MISSING+=("$lib")
    fi
done

if [ ${#MISSING[@]} -gt 0 ]; then
    echo ""
    echo "  [FAIL] Missing x86_64 libraries: ${MISSING[*]}"
    echo ""
    echo "  Install them with:"
    echo "    arch -x86_64 /usr/local/bin/brew install ${MISSING[*]}"
    echo ""
    exit 1
fi
echo "  [OK] All required x86_64 libraries present"

# Architecture sanity check
JPEG_ARCH="$(file "$X86_LIB/jpeg/lib/libjpeg.dylib" 2>/dev/null | grep -o 'x86_64\|arm64' | head -1)"
if [ "$JPEG_ARCH" != "x86_64" ]; then
    echo ""
    echo "  [FAIL] $X86_LIB/jpeg/lib/libjpeg.dylib is $JPEG_ARCH, expected x86_64"
    echo "         Check that /usr/local is an x86_64 Homebrew, not arm64."
    exit 1
fi
echo "  [OK] Library architecture: x86_64"

echo ""

# --- Build ---

echo "Building Pillow $PILLOW_VERSION from source..."
echo ""

INCLUDE_DIRS="$X86_LIB/zlib/include:$X86_LIB/jpeg/include:$X86_LIB/libtiff/include:$X86_LIB/freetype/include/freetype2:$X86_LIB/little-cms2/include"
LIB_DIRS="$X86_LIB/zlib/lib:$X86_LIB/jpeg/lib:$X86_LIB/libtiff/lib:$X86_LIB/freetype/lib:$X86_LIB/little-cms2/lib"
LINK_FLAGS="-L$X86_LIB/zlib/lib -L$X86_LIB/jpeg/lib -L$X86_LIB/libtiff/lib -L$X86_LIB/freetype/lib -L$X86_LIB/little-cms2/lib -ljpeg -ltiff -lfreetype -llcms2"
COMP_FLAGS="-I$X86_LIB/zlib/include -I$X86_LIB/jpeg/include -I$X86_LIB/libtiff/include -I$X86_LIB/freetype/include/freetype2 -I$X86_LIB/little-cms2/include"

C_INCLUDE_PATH="$INCLUDE_DIRS" \
LIBRARY_PATH="$LIB_DIRS" \
LDFLAGS="$LINK_FLAGS" \
CPPFLAGS="$COMP_FLAGS" \
$PIP_CMD install \
    --no-binary :all: \
    --no-cache-dir \
    --force-reinstall \
    --no-deps \
    --global-option="build_ext" \
    --global-option="--disable-jpeg2000" \
    --global-option="--disable-webp" \
    "Pillow==$PILLOW_VERSION"

echo ""

# --- Verify ---

echo "Verifying installation..."
echo ""

if [ -n "$PYTHON_CMD" ] && [ -x "$PYTHON_CMD" ]; then
    # Find _imaging.so
    IMAGING_SO="$($PYTHON_CMD -c "import PIL._imaging; print(PIL._imaging.__file__)" 2>/dev/null || true)"

    if [ -n "$IMAGING_SO" ] && [ -f "$IMAGING_SO" ]; then
        echo "Library dependencies for _imaging.so:"
        otool -L "$IMAGING_SO" | sed 's/^/  /'
        echo ""

        # Check none of the deps are from a .dylibs/ bundled dir
        if otool -L "$IMAGING_SO" | grep -q '\.dylibs/'; then
            echo "  [WARN] Still linking against bundled .dylibs/ --- fix may not be effective."
        else
            echo "  [OK] No bundled .dylibs/ references"
        fi
    fi

    # Test import
    if $PYTHON_CMD -c "from PIL import Image; print('  [OK] PIL import successful (%s)' % Image.__file__)" 2>/dev/null; then
        echo ""
        echo "======================================"
        echo "  Fix applied successfully!"
        echo "======================================"
    else
        echo ""
        echo "  [FAIL] PIL import still failing. Check errors above."
        exit 1
    fi
else
    echo "  (skipping import test --- no Python interpreter found)"
    echo ""
    echo "Build complete. Test manually with:"
    echo "  python -c 'from PIL import Image; print(Image.__file__)'"
fi

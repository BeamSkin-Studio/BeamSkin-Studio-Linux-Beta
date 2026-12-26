#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================="
echo "BeamSkin Studio - Linux Launcher"
echo "========================================="
echo ""

# -----------------------------------------------------------------------
# Make sure we're not still inside an unextracted archive.
#
# Some file managers (Nautilus, Dolphin, file-roller) let a user browse
# into a .zip/.tar.gz/.rar and run a script directly from a temporary
# mount/extraction point without ever extracting it to a real folder.
# Catch that early since every step after this will fail confusingly.
# -----------------------------------------------------------------------
LOWER_PATH="$(echo "$SCRIPT_DIR" | tr '[:upper:]' '[:lower:]')"

IS_ARCHIVE_MOUNT=0
case "$LOWER_PATH" in
    *.zip/*|*.rar/*|*.7z/*|*.tar.gz/*|*.tgz/*) IS_ARCHIVE_MOUNT=1 ;;
    */gvfs/*archive*|*/.gnome-desktop-thumbnailer*|*/gio-launch*) IS_ARCHIVE_MOUNT=1 ;;
    *"/tmp/mount"*|*"/run/user/"*"/gvfs"*) IS_ARCHIVE_MOUNT=1 ;;
esac

# Strongest signal of all: a real extracted copy of BeamSkin Studio always
# has main.py and requirements.txt sitting right next to this script.
if [ ! -f "$SCRIPT_DIR/main.py" ] || [ ! -f "$SCRIPT_DIR/requirements.txt" ]; then
    IS_ARCHIVE_MOUNT=1
fi

if [ "$IS_ARCHIVE_MOUNT" -eq 1 ]; then
    echo "============================================================"
    echo "ERROR: BeamSkin Studio doesn't look fully extracted!"
    echo "============================================================"
    echo ""
    echo "It looks like this script is running from inside a"
    echo "ZIP/RAR/TAR archive without extracting it first, or the"
    echo "extraction is incomplete (main.py / requirements.txt are"
    echo "missing from this folder)."
    echo ""
    echo "Detected folder:"
    echo "  $SCRIPT_DIR"
    echo ""
    echo "To fix this:"
    echo "  1. Extract the archive to a real folder, e.g.:"
    echo "       unzip BeamSkin-Studio-Linux-*.zip"
    echo "     (or use your file manager's Extract Here)"
    echo "  2. cd into the extracted folder"
    echo "  3. Run ./install_linux.sh from there first"
    echo "  4. Then run ./beamskin_studio.sh"
    echo ""
    [ -t 0 ] && read -p "Press Enter to exit..."
    exit 1
fi

# -----------------------------------------------------------------------
# Python discovery
#
# First the environment that install_linux.sh makes. Then, for packages
# that were installed in another way, the interpreters on PATH and in
# typical install locations - pyenv, deadsnakes/apt alt-installs,
# /opt/python*, manually built ones, etc.
# -----------------------------------------------------------------------

PYEXE=""
VENV_PY="${XDG_DATA_HOME:-$HOME/.local/share}/beamskin-studio-python/bin/python"

PATH_CANDIDATES=(python3.13 python3.12 python3.11 python3.14 python3 python3.10 python3.9 python)

# Globs are expanded below; nonexistent paths are simply skipped.
DISK_GLOBS=(
    "/usr/bin/python3.*"
    "/usr/local/bin/python3.*"
    "/opt/python3*/bin/python3*"
    "/opt/python*/bin/python3*"
    "$HOME/.pyenv/versions/*/bin/python3*"
    "$HOME/.local/bin/python3.*"
    "/snap/bin/python3*"
)

# Is this a Python (3.9+) with all the packages? They are only looked up: importing them all
# would take longer than the start of the app.
has_packages() {
    "$1" -c "
import sys
from importlib.util import find_spec
sys.exit(0 if sys.version_info >= (3, 9) and all(map(find_spec, ('PySide6', 'PIL', 'requests', 'imageio', 'numpy'))) else 1)
" &> /dev/null
}

if [ -x "$VENV_PY" ] && has_packages "$VENV_PY"; then
    PYEXE="$VENV_PY"
fi

if [ -z "$PYEXE" ]; then
    echo "Detecting compatible Python installation..."
    for cand in "${PATH_CANDIDATES[@]}"; do
        if command -v "$cand" &> /dev/null && has_packages "$cand"; then
            PYEXE="$(command -v "$cand")"
            break
        fi
    done
fi

if [ -z "$PYEXE" ]; then
    shopt -s nullglob
    for pattern in "${DISK_GLOBS[@]}"; do
        for cand in $pattern; do
            [ -x "$cand" ] || continue
            # Skip *-config, *-gdb.py, idle3, etc. that also match the glob
            base="$(basename "$cand")"
            [[ "$base" =~ ^python3(\.[0-9]+)?$ ]] || continue
            if has_packages "$cand"; then
                PYEXE="$cand"
                break 2
            fi
        done
    done
    shopt -u nullglob
fi

if [ -z "$PYEXE" ]; then
    MESSAGE="BeamSkin Studio is not set up yet: no Python with all the required packages was found.

Open a terminal in this folder and run:
    bash install_linux.sh"
    echo "$MESSAGE"
    echo ""
    if [ -t 0 ]; then
        read -p "Run the installation now? (y/n) " -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            exec bash "$SCRIPT_DIR/install_linux.sh"
        fi
    elif command -v zenity &> /dev/null; then       # (started from the file manager: no terminal to read in)
        zenity --error --no-wrap --title "BeamSkin Studio" --text "$MESSAGE"
    elif command -v kdialog &> /dev/null; then
        kdialog --title "BeamSkin Studio" --error "$MESSAGE"
    elif command -v notify-send &> /dev/null; then
        notify-send "BeamSkin Studio" "$MESSAGE"
    fi
    exit 1
fi

echo "✓ Using Python: $PYEXE ($("$PYEXE" --version 2>&1))"
echo "Launching BeamSkin Studio..."
echo ""

"$PYEXE" main.py "$@"
STATUS=$?

if [ $STATUS -ne 0 ]; then
    echo ""
    echo "BeamSkin Studio exited with an error (code $STATUS)."
    echo "If it did not start at all, run  bash install_linux.sh  again: it checks the"
    echo "system libraries and repairs what is missing."
    [ -t 0 ] && read -p "Press Enter to exit..."
fi
exit $STATUS

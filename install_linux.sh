#!/bin/bash

echo "============================================================"
echo "BeamSkin Studio - Linux Installation"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------
# Detect running from inside an unextracted archive mount.
#
# Some file managers (Nautilus, Dolphin, file-roller) let a user browse
# into a .zip/.tar.gz/.rar and run a script directly from a temporary
# mount/extraction point without ever extracting it to a real folder.
# Catch that early since every step after this will fail confusingly.
# -----------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOWER_PATH="$(echo "$SCRIPT_DIR" | tr '[:upper:]' '[:lower:]')"

IS_ARCHIVE_MOUNT=0
case "$LOWER_PATH" in
    *.zip/*|*.rar/*|*.7z/*|*.tar.gz/*|*.tgz/*) IS_ARCHIVE_MOUNT=1 ;;
    */gvfs/*archive*|*/.gnome-desktop-thumbnailer*|*/gio-launch*) IS_ARCHIVE_MOUNT=1 ;;
    *"/tmp/mount"*|*"/run/user/"*"/gvfs"*) IS_ARCHIVE_MOUNT=1 ;;
esac

# Strongest signal of all: a real extracted copy of BeamSkin Studio always
# has main.py and requirements.txt sitting right next to this script. Their
# absence means either the archive was never extracted, or the extraction
# was incomplete/corrupted - either way, manual extraction is the fix.
if [ ! -f "$SCRIPT_DIR/main.py" ] || [ ! -f "$SCRIPT_DIR/requirements.txt" ]; then
    IS_ARCHIVE_MOUNT=1
fi

if [ "$IS_ARCHIVE_MOUNT" -eq 1 ]; then
    echo "============================================================"
    echo "ERROR: You're running this from inside an archive!"
    echo "============================================================"
    echo ""
    echo "It looks like you're running this script from inside a"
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
    echo "  3. Run ./install_linux.sh from there"
    echo ""
    read -p "Press Enter to exit..."
    exit 1
fi

if [[ "$OSTYPE" != "linux"* ]]; then
    echo "ERROR: This script is for Linux systems only!"
    echo "Current OS: $OSTYPE"
    exit 1
fi

if [ "$(id -u)" -eq 0 ]; then
    echo "NOTE: You are running this as root. BeamSkin Studio is then only set up for root."
    echo "      Run it as your own user instead; it asks for the password where it needs it."
    echo ""
fi

if [ -f /etc/os-release ]; then
    # (in a subshell: the file sets NAME, VERSION and more)
    echo "Detected distribution: $(. /etc/os-release && echo "$PRETTY_NAME")"
else
    echo "WARNING: Could not detect Linux distribution"
fi

# The package manager says more than the name of the distribution: there are hundreds of those.
MANAGER=""
for tool in apt-get dnf pacman zypper; do
    if command -v "$tool" &> /dev/null; then
        MANAGER="$tool"
        break
    fi
done

SUDO="sudo"
[ "$(id -u)" -eq 0 ] && SUDO=""

echo ""

# -----------------------------------------------------------------------
# Where the Python packages go: an environment of their own.
#
# Current distributions refuse "pip install" into the system's Python
# ("externally-managed-environment"). The environment is not inside the
# app's folder, because an update of the app removes files it does not know
# there, and a new version in another folder can use it again.
# beamskin_studio.sh looks for it in the same place.
# -----------------------------------------------------------------------
VENV="${XDG_DATA_HOME:-$HOME/.local/share}/beamskin-studio-python"
VENV_PY="$VENV/bin/python"

# -----------------------------------------------------------------------
# System packages
#
# PySide6 brings Qt along, but Qt uses these libraries of the system. The
# most common one to be missing is xcb-cursor: without it no window opens.
# -----------------------------------------------------------------------
case "$MANAGER" in
    apt-get)
        LIBRARIES=(libgl1 libegl1 libopengl0 libxcb-cursor0 libxkbcommon-x11-0 libxcb-icccm4
                   libxcb-keysyms1 libxcb-image0 libxcb-render-util0 libxcb-shape0 libxcb-xinerama0
                   libxcb-xkb1 libdbus-1-3 libfontconfig1 libnss3 libxcomposite1 libxdamage1
                   libxrandr2 libxtst6 libxkbfile1 libasound2t64 libasound2 libvulkan1
                   mesa-vulkan-drivers)
        EMOJI=fonts-noto-color-emoji
        ;;
    dnf)
        LIBRARIES=(mesa-libGL mesa-libEGL libglvnd-opengl xcb-util-cursor libxkbcommon-x11 xcb-util-wm
                   xcb-util-keysyms xcb-util-image xcb-util-renderutil nss libXcomposite libXdamage
                   libXrandr libXtst libxkbfile alsa-lib vulkan-loader mesa-vulkan-drivers)
        EMOJI=google-noto-color-emoji-fonts
        ;;
    pacman)
        LIBRARIES=(mesa libglvnd xcb-util-cursor libxkbcommon-x11 xcb-util-wm xcb-util-keysyms
                   xcb-util-image xcb-util-renderutil nss libxcomposite libxdamage libxrandr libxtst
                   libxkbfile alsa-lib vulkan-icd-loader)
        EMOJI=noto-fonts-emoji
        ;;
    zypper)
        LIBRARIES=(Mesa-libGL1 Mesa-libEGL1 libglvnd libxcb-cursor0 libxkbcommon-x11-0 libxcb-icccm4
                   libxcb-keysyms1 libxcb-image0 libxcb-render-util0 mozilla-nss libXcomposite1
                   libXdamage1 libXrandr2 libXtst6 libxkbfile1 libasound2 libvulkan1)
        EMOJI=google-noto-coloremoji-fonts
        ;;
    *)
        LIBRARIES=()
        EMOJI=""
        ;;
esac

# Installs those of the given packages that this distribution has. Not being able to is no reason
# to stop: on systems with a read-only base (SteamOS, Bazzite, ...) most of them are there already.
install_packages() {
    local package known=()
    case "$MANAGER" in
        apt-get)
            $SUDO apt-get update
            for package in "$@"; do
                # (libasound2 is only a name since Ubuntu 24.04: it has no version of its own)
                if apt-cache policy "$package" 2>/dev/null | grep -q "Candidate: [^(]"; then
                    known+=("$package")
                fi
            done
            [ ${#known[@]} -gt 0 ] && $SUDO apt-get install -y "${known[@]}"
            ;;
        dnf)
            if dnf --version 2>/dev/null | head -n 1 | grep -q "dnf5"; then
                $SUDO dnf install -y --skip-unavailable "$@"
            else
                $SUDO dnf install -y --setopt=strict=0 "$@"
            fi
            ;;
        pacman)
            for package in "$@"; do
                pacman -Si "$package" &> /dev/null && known+=("$package")
            done
            [ ${#known[@]} -gt 0 ] && $SUDO pacman -S --needed --noconfirm "${known[@]}"
            ;;
        zypper)
            $SUDO zypper --non-interactive --ignore-unknown install "$@"
            ;;
        *)
            echo "No known package manager (apt, dnf, pacman, zypper) was found."
            return 1
            ;;
    esac
}

# -----------------------------------------------------------------------
# manual_fallback
#
# Printed whenever an install step can't be verified. Mirrors the
# "Manual Install" and "Troubleshooting" tabs on the BeamSkin Studio
# website so users get the same guidance here as they would there.
# -----------------------------------------------------------------------
manual_fallback() {
    echo ""
    echo "============================================================"
    echo "ERROR: Automatic installation could not be verified."
    echo "============================================================"
    echo ""
    echo "Please install manually instead:"
    echo ""
    echo "  1. Make sure Python 3.10+ (3.12 recommended) is installed:"
    case "$MANAGER" in
        apt-get) echo "       sudo apt install python3 python3-pip python3-venv" ;;
        dnf)     echo "       sudo dnf install python3 python3-pip" ;;
        pacman)  echo "       sudo pacman -S python" ;;
        zypper)  echo "       sudo zypper install python3 python3-pip" ;;
        *)       echo "       Install python3 and python3-pip using your package manager." ;;
    esac
    echo ""
    echo "  2. Open a terminal in this folder and run:"
    echo "       python3 -m venv \"$VENV\""
    echo "       \"$VENV_PY\" -m pip install -r requirements.txt"
    echo ""
    echo "Common issues:"
    echo "  - 'error: externally-managed-environment': pip was used without the"
    echo "    environment of step 2. Use exactly the two lines above."
    echo "  - 'could not load the Qt platform plugin xcb', or libGL is missing:"
    if [ ${#LIBRARIES[@]} -gt 0 ]; then
        echo "      sudo ${MANAGER/pacman/pacman -S} $([ "$MANAGER" = pacman ] || echo install) ${LIBRARIES[*]/libasound2*/}" | fold -s -w 78 | sed '2,$s/^/        /'
    else
        echo "      Install xcb-util-cursor (libxcb-cursor0), libxkbcommon-x11, mesa and nss."
    fi
    echo "  - permission denied running scripts:"
    echo "      chmod +x install_linux.sh beamskin_studio.sh"
    echo "  - nothing works: delete this folder, the downloaded ZIP and"
    echo "    $VENV,"
    echo "    re-download a fresh copy, and try again."
    echo ""
    echo "Still stuck? Please report it with the error above at:"
    echo "  https://github.com/BeamSkin-Studio/BeamSkin-Studio-Linux-Beta/issues"
    echo ""
}

# -----------------------------------------------------------------------
# Python discovery
#
# Checks PATH first for common interpreter names/versions, then falls
# back to scanning typical install locations on disk - pyenv, alt
# installs, /opt/python*, snap, etc. - for systems where python3 exists
# but isn't (fully) registered on PATH. Only if nothing is found at all
# do we fall through to installing a fresh Python via the package manager.
# The versions in front are those every package is made for (the 3D
# preview's wgpu needs 3.11).
# -----------------------------------------------------------------------

PYEXE=""

PATH_CANDIDATES=(python3.13 python3.12 python3.11 python3.14 python3 python3.10 python3.9)

DISK_GLOBS=(
    "/usr/bin/python3.*"
    "/usr/local/bin/python3.*"
    "/opt/python3*/bin/python3*"
    "/opt/python*/bin/python3*"
    "$HOME/.pyenv/versions/*/bin/python3*"
    "$HOME/.local/bin/python3.*"
    "/snap/bin/python3*"
)

is_valid_python() {
    local cand="$1"
    [ -x "$cand" ] || command -v "$cand" &> /dev/null || return 1
    "$cand" -c "import sys; exit(0 if sys.version_info>=(3,9) else 1)" &> /dev/null
}

find_python() {
    local cand pattern base
    for cand in "${PATH_CANDIDATES[@]}"; do
        if command -v "$cand" &> /dev/null && is_valid_python "$cand"; then
            PYEXE="$(command -v "$cand")"
            return 0
        fi
    done
    shopt -s nullglob
    for pattern in "${DISK_GLOBS[@]}"; do
        for cand in $pattern; do
            [ -x "$cand" ] || continue
            base="$(basename "$cand")"
            [[ "$base" =~ ^python3(\.[0-9]+)?$ ]] || continue
            if is_valid_python "$cand"; then
                PYEXE="$cand"
                shopt -u nullglob
                return 0
            fi
        done
    done
    shopt -u nullglob
    return 1
}

echo "[1/5] Checking for an existing Python 3 installation..."

if ! find_python; then
    echo "✗ No usable Python 3 (3.9+) found on PATH or in common install locations!"
    echo ""
    echo "Installing Python 3 via package manager..."
    case "$MANAGER" in
        apt-get) install_packages python3 python3-pip python3-venv ;;
        pacman)  install_packages python ;;
        *)       install_packages python3 python3-pip ;;
    esac
    if ! find_python; then
        echo "ERROR: Failed to install Python 3!"
        manual_fallback
        exit 1
    fi
fi
echo "✓ Found Python 3: $("$PYEXE" --version 2>&1) ($PYEXE)"

echo ""

echo "[2/5] Preparing BeamSkin Studio's own Python environment..."
echo "      $VENV"

# An environment stops working when the Python it was made with is replaced by a newer one.
if [ -d "$VENV" ] && ! { "$VENV_PY" -c "import sys" && "$VENV_PY" -m pip --version; } &> /dev/null; then
    echo "The environment that is there no longer works - making a new one."
    rm -rf -- "$VENV"
fi

make_environment() {
    mkdir -p "$(dirname "$VENV")" && "$PYEXE" -m venv "$VENV" && "$VENV_PY" -m pip --version &> /dev/null
}

if [ -x "$VENV_PY" ]; then
    echo "✓ It is there already"
elif make_environment 2> /dev/null; then
    echo "✓ Created"
else
    # Debian and Ubuntu keep this part of Python in a package of its own.
    rm -rf -- "$VENV"
    echo "Python's venv module is missing - installing it..."
    MINOR="$("$PYEXE" -c "import sys; print('%d.%d' % sys.version_info[:2])")"
    case "$MANAGER" in
        apt-get) install_packages "python$MINOR-venv" python3-venv python3-pip ;;
        pacman)  install_packages python ;;
        *)       install_packages python3 python3-pip ;;
    esac
    if ! make_environment; then
        rm -rf -- "$VENV"
        echo "ERROR: Could not create the Python environment!"
        manual_fallback
        exit 1
    fi
    echo "✓ Created"
fi

echo ""

echo "[3/5] Installing the Python packages..."
echo ""
echo "This may take a few minutes..."
echo ""

"$VENV_PY" -m pip install --quiet --upgrade pip || echo "⚠ pip could not be upgraded, continuing anyway..."

if "$VENV_PY" -m pip install -r "$SCRIPT_DIR/requirements.txt"; then
    echo "✓ Packages installed from requirements.txt"
else
    # One package that does not exist for this system stops all of them: one by one then.
    echo ""
    echo "⚠ Not everything could be installed at once - trying the packages one by one..."
    for package in "PySide6>=6.9.0" "Pillow>=10.0.0" "requests>=2.31.0" "numpy>=1.24" "imageio>=2.28.0" "deep-translator>=1.11.4"; do
        if ! "$VENV_PY" -m pip install "$package"; then
            echo ""
            echo "ERROR: Failed to install $package!"
            manual_fallback
            exit 1
        fi
    done
    for package in "wgpu>=0.32,<0.33" "msgpack>=1.0" "zstandard>=0.21"; do
        "$VENV_PY" -m pip install "$package" \
            || echo "⚠ $package could not be installed. BeamSkin Studio runs without it (the 3D preview is simpler then)."
    done
fi

# PySide6's packages share a few files, and pip deletes them when it replaces an old version: they are put back.
if [ ! -f "$("$VENV_PY" -c "from importlib.metadata import distribution as d; print(d('PySide6_Essentials').locate_file('PySide6/__init__.py'))")" ]; then
    echo "Completing PySide6..."
    "$VENV_PY" -c "import subprocess, sys; from importlib.metadata import version; sys.exit(subprocess.call([sys.executable, '-m', 'pip', 'install', '--quiet', '--force-reinstall', '--no-deps', 'PySide6_Essentials==' + version('PySide6_Essentials')]))"
fi

echo ""

echo "[4/5] Checking the system libraries Qt needs..."

# Asks the loader itself: which libraries of Qt's window part and of its web view (the 3D view of
# the Skin Maker) are not on this system?
missing_libraries() {
    local qt file
    qt="$("$VENV_PY" -c "import os, PySide6; print(os.path.join(os.path.dirname(PySide6.__file__), 'Qt'))" 2>/dev/null)"
    for file in "$qt/plugins/platforms/libqxcb.so" "$qt/lib/libQt6Gui.so.6" "$qt/lib/libQt6WebEngineCore.so.6"; do
        [ -f "$file" ] && ldd "$file" 2>/dev/null | awk '/not found/ {print $1}'
    done | sort -u
}

if command -v ldd &> /dev/null; then
    MISSING="$(missing_libraries)"
else
    MISSING=""
fi
WANTED=()
[ -n "$MISSING" ] && WANTED+=("${LIBRARIES[@]}")
# Many buttons have a small picture that is a letter (an emoji). Without a font for them: empty boxes.
if [ -n "$EMOJI" ] && command -v fc-list &> /dev/null && [ -z "$(fc-list ':charset=1f3a8' 2>/dev/null)" ]; then
    WANTED+=("$EMOJI")
fi
# (brings the open window to the front when BeamSkin Studio is started twice)
command -v wmctrl &> /dev/null || WANTED+=(wmctrl)

if [ -n "$MISSING" ]; then
    echo "✗ Missing:" $MISSING
fi
if [ ${#WANTED[@]} -gt 0 ]; then
    echo "Installing: ${WANTED[*]}"
    echo ""
    install_packages "${WANTED[@]}" || echo "⚠ Not all of them could be installed."
fi
if command -v ldd &> /dev/null; then
    MISSING="$(missing_libraries)"
fi
if [ -n "$MISSING" ]; then
    echo "⚠ Still missing:" $MISSING
    echo "  If BeamSkin Studio does not start, install the packages that contain them."
else
    echo "✓ All libraries are there"
fi

echo ""

echo "[5/5] Verifying the installation..."
echo ""

verify() {      # module, name
    local version
    if ! version="$("$VENV_PY" -c "import $1 as m; print(getattr(m, '__version__', ''))")"; then
        echo "ERROR: $2 verification failed!"
        manual_fallback
        exit 1
    fi
    echo "✓ $2 $version"
}
verify PySide6 PySide6
verify PySide6.QtWidgets "Qt windows"
verify PIL Pillow
verify requests Requests
verify numpy NumPy
verify imageio imageio
"$VENV_PY" -c "import wgpu" &> /dev/null && echo "✓ wgpu" \
    || echo "⚠ wgpu does not work here: the 3D preview uses its simpler OpenGL renderer."
"$VENV_PY" -c "import PySide6.QtWebEngineCore" &> /dev/null && echo "✓ Qt web view" \
    || echo "⚠ Qt's web view does not work here: the Skin Maker has no 3D view."

echo ""
echo "============================================================"
echo "Installation Complete!"
echo "============================================================"
echo ""
echo "To run BeamSkin Studio:"
echo "  ./beamskin_studio.sh"
echo ""
if ! command -v wine &> /dev/null; then
    echo "Optional: with Wine (or Proton from Steam) the Skin Maker can also run plugins made for"
    echo "Paint.NET and Photoshop. Get it with your package manager: the package is called wine."
    echo ""
fi

chmod +x "$SCRIPT_DIR/beamskin_studio.sh" 2> /dev/null

read -p "Would you like to launch BeamSkin Studio now? (y/n) " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    echo ""
    exec bash "$SCRIPT_DIR/beamskin_studio.sh"
fi

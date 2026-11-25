#!/usr/bin/env bash
set -e

echo "=== Xilinx ISE 14.7 WebPACK Installer & Modern Linux Patch ==="

INSTALLER_DIR="/run/media/ayoub/Data/Xilinx_ISE_DS_Lin_14.7_1015_1/Xilinx_ISE_DS_Lin_14.7_1015_1"
TARGET_DIR="/opt/Xilinx"

if [ ! -d "$INSTALLER_DIR" ]; then
    echo "ERROR: Installer directory not found at $INSTALLER_DIR"
    exit 1
fi

# 1. Install prerequisites if missing
echo "[1/4] Checking system compatibility packages..."
sudo pacman -S --needed --noconfirm ncurses5-compat-libs

# 2. Run batch installation
echo "[2/4] Installing Xilinx ISE WebPACK to $TARGET_DIR (this may take 3-5 minutes)..."
sudo mkdir -p "$TARGET_DIR"
cd "$INSTALLER_DIR"

sudo LD_LIBRARY_PATH="$(pwd)/lib/lin64:$LD_LIBRARY_PATH" \
    ./bin/lin64/batchxsetup -batch install_webpack.txt

# 3. Apply modern Linux glibc / libPortability patch
echo "[3/4] Applying modern Linux compatibility patches (libPortability)..."
if [ -d "$TARGET_DIR/14.7/ISE_DS/ISE/lib/lin64" ]; then
    cd "$TARGET_DIR/14.7/ISE_DS/ISE/lib/lin64"
    if [ -f "libPortabilityNOSH.so" ]; then
        sudo cp -f libPortability.so libPortability.so.orig 2>/dev/null || true
        sudo cp -f libPortabilityNOSH.so libPortability.so
    fi
fi

if [ -d "$TARGET_DIR/14.7/ISE_DS/common/lib/lin64" ]; then
    cd "$TARGET_DIR/14.7/ISE_DS/common/lib/lin64"
    if [ -f "libPortabilityNOSH.so" ]; then
        sudo cp -f libPortability.so libPortability.so.orig 2>/dev/null || true
        sudo cp -f libPortabilityNOSH.so libPortability.so
    fi
fi

# 4. Create desktop/terminal launcher
echo "[4/4] Creating launcher command 'ise'..."
mkdir -p "$HOME/.local/bin"
cat << "EOF" > "$HOME/.local/bin/ise"
#!/usr/bin/env bash
# Source ISE environment
if [ -f /opt/Xilinx/14.7/ISE_DS/settings64.sh ]; then
    source /opt/Xilinx/14.7/ISE_DS/settings64.sh >/dev/null 2>&1
fi
exec /opt/Xilinx/14.7/ISE_DS/ISE/bin/lin64/ise "$@"
EOF
chmod +x "$HOME/.local/bin/ise"

echo ""
echo "======================================================================"
echo " Xilinx ISE 14.7 WebPACK has been installed successfully!"
echo " Type 'ise' in your terminal or application launcher to open it."
echo "======================================================================"

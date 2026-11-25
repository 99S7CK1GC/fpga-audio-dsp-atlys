#!/usr/bin/env bash
set -e

echo "=== Digilent Atlys Spartan-6 Environment Setup & Fix ==="

# 1. Install udev rules with override protection
echo "[1/3] Configuring Digilent udev rules..."
sudo bash -c 'cat << "EOF" > /etc/udev/rules.d/52-digilent-usb.rules
# Digilent Adept USB devices (Atlys, Nexys, Basys, etc.)
ATTR{idVendor}=="1443", MODE:="666", GROUP="uucp"
ACTION=="add", ATTR{idVendor}=="1443", MODE:="666", GROUP="uucp"
ACTION=="add", ATTR{idVendor}=="0403", ATTR{manufacturer}=="Digilent", MODE:="666", GROUP="uucp"
EOF'

sudo rm -f /etc/udev/rules.d/52-digilent-usb.rules.pacnew
sudo udevadm control --reload-rules
sudo udevadm trigger
echo "udev rules updated."

# 2. Register shared libraries in system dynamic linker (ldconfig)
echo "[2/3] Registering Digilent shared libraries in ldconfig..."
sudo bash -c 'echo "/usr/lib/digilent/adept" > /etc/ld.so.conf.d/digilent-adept.conf'
sudo ldconfig
echo "Dynamic linker cache updated (libdmgr.so.2 registered)."

# 3. Test djtgcfg
echo "[3/3] Checking connected Digilent hardware..."
djtgcfg enum || true

echo ""
echo "=== Setup complete! ==="

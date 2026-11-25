#!/usr/bin/env bash
set -e

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
ISE_SETTINGS="/run/media/ayoub/Data/Xilinx/14.7/ISE_DS/settings64.sh"

if [ ! -f "$ISE_SETTINGS" ]; then
    echo "ERROR: Xilinx ISE 14.7 not found at $ISE_SETTINGS"
    exit 1
fi

source "$ISE_SETTINGS" >/dev/null 2>&1

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

# Copy memory initialization file so XST resolves $readmemh cleanly
cp "$PROJECT_ROOT/hdl/sine_lut_256.hex" "$BUILD_DIR/"

# Generate XST Project File
cat << EOF > atlys_audio.prj
verilog work "$PROJECT_ROOT/hdl/dds_sine_gen.v"
verilog work "$PROJECT_ROOT/hdl/ac97_controller.v"
verilog work "$PROJECT_ROOT/hdl/atlys_audio_top.v"
EOF

# Generate XST Script
cat << EOF > atlys_audio.xst
run
-ifn atlys_audio.prj
-ifmt mixed
-ofn atlys_audio_top
-ofmt NGC
-p xc6slx45-2-csg324
-top atlys_audio_top
-opt_mode Speed
-opt_level 1
EOF

echo "[1/5] Running Synthesis (XST)..."
xst -ifn atlys_audio.xst -ofn atlys_audio_top.srp

echo "[2/5] Running Translate (NGDBuild)..."
ngdbuild -dd _ngo -nt timestamp -uc "$PROJECT_ROOT/constraints/atlys_audio.ucf" -p xc6slx45-csg324-2 atlys_audio_top.ngc atlys_audio_top.ngd

echo "[3/5] Running Map (MAP)..."
map -p xc6slx45-csg324-2 -w -logic_opt off -ol high -t 1 -xt 0 -register_duplication off -r 4 -global_opt off -mt 2 -ir off -pr off -lc off -power off -o atlys_audio_top_map.ncd atlys_audio_top.ngd atlys_audio_top.pcf

echo "[4/5] Running Place & Route (PAR)..."
par -w -ol high -mt 4 atlys_audio_top_map.ncd atlys_audio_top.ncd atlys_audio_top.pcf

echo "[5/5] Generating Bitstream (BitGen)..."
bitgen -w -g StartupClk:Cclk atlys_audio_top.ncd "$PROJECT_ROOT/atlys_audio_top.bit" atlys_audio_top.pcf

echo ""
echo "======================================================================"
echo " SUCCESS! Bitstream generated at:"
echo " $PROJECT_ROOT/atlys_audio_top.bit"
echo "======================================================================"

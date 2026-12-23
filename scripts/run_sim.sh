#!/bin/bash
# Simulate Space Invaders on the whole PROC with GHDL. The framebuffer writes go to
# sim/vram_writes.txt, which scripts/render_frames.py turns into images.
#
#   make compile_invaders_sim
#   bash scripts/run_sim.sh [--stop-time=Xms]
#
# The default, 50 ms of simulated time, gives about 13 frames (one every 4 ms).
set -e

GHDL=${GHDL:-ghdl}
WD=ghdl_work

if ! command -v "$GHDL" > /dev/null; then
    echo "ERROR: ghdl not found. README.md, \"Run it\", says how to install it"
    exit 1
fi
if [ ! -f mem/invaders_sim.mem ]; then
    echo "ERROR: mem/invaders_sim.mem not found. Run: make compile_invaders_sim"
    exit 1
fi

echo "=== Compiling VHDL design ==="
mkdir -p $WD/unisim $WD/xpm $WD/work sim
"$GHDL" -a --std=08 --work=unisim --workdir=$WD/unisim vhd/sim/unisim_mock.vhd
"$GHDL" -a --std=08 --work=xpm --workdir=$WD/xpm vhd/sim/xpm_mock.vhd
FLAGS="--std=08 --work=work --workdir=$WD/work -P$WD/unisim -P$WD/xpm"
# PS_Link_sim stands in for the Vivado block design (Zynq PS, DDR, HDMI)
for f in PKG CPU_PO CPU_CSR CPU_CND CPU_PC CPU RAM32 IP_LED IP_PIN \
         IP_PLIC IP_CLINT PROC_bus sync_debounce reset_sync \
         hdmi/{HDMI_pkg,ControlEncoder,TERC4Encoder,TMDSEncoder,VideoEncoder} \
         hdmi/{VIC_Interpreter,GeneRGB,Debug_Switch_Sel,OutputSERDES,ClockGen} \
         hdmi/{ClockGenApprox,HDMI_PC,HDMI_PO,HDMI_Controller,HDMI_simple} \
         hdmi/{HDMI_AXI_Master,HDMI_AXI,HDMI_AXI_Slave,HDMI_ENV} \
         axi/PROC_AXI sim/PS_Link_sim PROC bench/tb_video_dump; do
    "$GHDL" -a $FLAGS "vhd/$f.vhd"
done
"$GHDL" -e $FLAGS tb_video_dump

STOP_TIME=${1:---stop-time=50ms}
echo "=== Simulating ($STOP_TIME) ==="
"$GHDL" -r $FLAGS tb_video_dump --max-stack-alloc=512 --ieee-asserts=disable $STOP_TIME

# grep -c prints 0 when nothing matches, but exits 1
writes=$(grep -cE '^[0-9A-F]{8} ' sim/vram_writes.txt || true)
ticks=$(grep -c '^FRAME_TICK' sim/vram_writes.txt || true)
echo "sim/vram_writes.txt: $writes pixel writes, $ticks frame ticks"

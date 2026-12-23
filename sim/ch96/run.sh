#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=template/sys/psram
# The template model ends reads after a word in practice. For longer
# frames increment its byte address on *every* low nibble, including
# after the first two bytes. Never edit the checked-out submodule.
# Model pull-downs with tri0 in the bench. An actively driven idle
# value would contend with the host for tACLK after CS falls. Skip the
# 16 MiB zero-fill so reads of unwritten locations remain detectable.
sed -e "s/if (rnib == 3'd1) baddr/if (rnib[0]) baddr/" \
    -e "/pad_drv <= IDLE_NS;/{n;s/1'b1/1'b0/;}" \
    -e '/initial for (k = 0; k < DEPTH;/d' \
    "$base/sim/aps6404l_model.sv" > "$work/aps6404l_model.sv"
iverilog -g2012 -Ptb_ch96.RETRY="${RETRY:-0}" -DMISTER_CHAMELEON96 -s tb_ch96 -o "$work/test" \
    sim/ch96/tb_ch96.sv rtl/ext_ram_sdram.sv rtl/cart_backer.sv \
    rtl/ch96/{x16_psram,psram}.sv "$base"/{psram_cal3,psram_dps}.sv \
    "$work/aps6404l_model.sv"
vvp "$work/test" "$@"

iverilog -g2012 -i -DMISTER_CHAMELEON96 -s tb_vera_bus -o "$work/vera" \
    sim/ch96/tb_vera_bus.sv x16.sv vera/fpga/source/{top,reset_sync}.v
vvp "$work/vera"

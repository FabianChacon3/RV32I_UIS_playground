#!/usr/bin/env bash
set -euo pipefail

# Use the lowRISC FuseSoC and Edalize forks for the generated generic primitives.
for source in ibex fusesoc edalize; do
  mkdir "/tmp/$source"
  tar -xf "/out/${source}_source.tar" -C "/tmp/$source"
done
export PYTHONPATH=/tmp/fusesoc:/tmp/edalize:${PYTHONPATH:-}
cd /tmp
verilator --version
fusesoc --version
fusesoc --cores-root=/tmp/ibex --cores-root=/bench run --setup \
  --build-root=/tmp/model uis:rv32i:pipeline_compare

cd /tmp/model/default-verilator
# DV DPI libraries from the dependency graph are unused by this SV-only bench.
sed -e '/^--Mdir /d' -e '/^--lint-only$/d' -e '/^--exe$/d' -e '/\.[cC]c\?\(pp\)\?$/d' \
  uis_rv32i_pipeline_compare_0.1.vc >sources.vc
extra_flags=()
if [[ -f /out/fpga_register_file ]]; then extra_flags+=("-DIBEX_FPGA_RF"); fi
verilator --binary --timing --assert -j 2 -Wno-fatal "${extra_flags[@]}" -f sources.vc \
  --top-module tb_ibex --Mdir obj_dir -o simulate
binary=$PWD/obj_dir/simulate

while IFS= read -r program; do
  cd "/out/ibex/$program"
  "$binary" "+image=/out/$program.mem" >simulacion.log 2>&1 || {
    cat simulacion.log >&2
    exit 1
  }
  printf '%s\n' "$program"
  cat simulacion.log
done < /out/ibex/programs.txt

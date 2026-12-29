#!/usr/bin/env bash
set -euo pipefail

for source in ibex fusesoc edalize; do
    mkdir "/tmp/$source"
    tar -xf "/reference/${source}_source.tar" -C "/tmp/$source"
done
export PYTHONPATH=/tmp/fusesoc:/tmp/edalize:${PYTHONPATH:-}
cd /tmp
fusesoc --cores-root=/tmp/ibex --cores-root=/bench run --setup \
    --build-root=/tmp/model uis:rv32i:pipeline_compare
cd /tmp/model/default-verilator
sv2v --version
python - <<'PY'
import pathlib, shlex, subprocess
args = []
for line in pathlib.Path('uis_rv32i_pipeline_compare_0.1.vc').read_text().splitlines():
    for word in shlex.split(line):
        if word.startswith('+incdir+'):
            args.extend(['-I', word.removeprefix('+incdir+')])
        elif word.endswith(('.sv', '.v')) and not word.endswith('tb_ibex.sv'):
            args.append(word)
pathlib.Path('/out/sources.txt').write_text('\n'.join(args) + '\n')
with open('/out/ibex_fpga.v', 'w') as output:
    subprocess.run(['sv2v', '-DSYNTHESIS', *args, '/optimization/ibex_fpga.sv'],
                   stdout=output, check=True)
# Vivado rejects the nonconstant initializer on this unused lint-reduction
# signal. A continuous wire assignment preserves its sole expression.
converted = pathlib.Path('/out/ibex_fpga.v')
text = converted.read_text()
assert text.count('reg unused_scramble_inputs =') == 1
converted.write_text(text.replace('reg unused_scramble_inputs =', 'wire unused_scramble_inputs ='))
# Preserve the native FPGA register file: sv2v flattens its unpacked RAM
# into a packed vector, preventing Vivado from inferring distributed RAM.
import re, shutil
text = converted.read_text()
native, count = re.subn(r'(?ms)^module ibex_register_file_fpga\b.*?^endmodule\s*', '', text)
assert count == 1
pathlib.Path('/out/ibex_fpga_native.v').write_text(native)
shutil.copyfile('/tmp/ibex/rtl/ibex_register_file_fpga.sv', '/out/ibex_register_file_fpga.sv')
PY

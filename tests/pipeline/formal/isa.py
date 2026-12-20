"""Build the passive RVFI adapter and run pinned upstream RV32I instruction checks."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from uuid import uuid4
from zipfile import ZipFile, ZIP_DEFLATED
from run import IMAGE, COMMON, ROOT, REPO

PIN = "c992aa61fdfe0846c5ed90324c596202a1c69b76"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    upstream = ROOT.parent / "build/riscv-formal"
    if not upstream.exists():
        subprocess.run(["git", "clone", "https://github.com/YosysHQ/riscv-formal.git", str(upstream)], check=True)
    git = ["git", "-c", f"safe.directory={upstream.as_posix()}", "-C", str(upstream)]
    revision = subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip()
    if revision != PIN:
        raise RuntimeError(f"Expected riscv-formal {PIN}, got {revision}")
    subprocess.run(git + ["diff", "--exit-code", "HEAD"], check=True)
    build = ROOT.parent / "build" / ("isa_" + uuid4().hex[:12])
    work = build / "cores/uis"
    work.mkdir(parents=True)
    print(f"Run directory: {build}", flush=True)
    for folder in ("checks", "insns"):
        shutil.copytree(upstream / folder, build / folder)
    checker = build / "checks/rvfi_insn_check.sv"
    checker.write_text(checker.read_text().replace(
        "endmodule", "always @(posedge clock) if (!reset) cover(valid && spec_valid);\nendmodule"))
    for source in (REPO / "core/pipeline").glob("*.v"):
        text = source.read_text()
        if source.name == "RV32I_Pipe.v":
            text = text.replace("output reg [6:0] READINGP1", "output reg [6:0] READINGP1, `RVFI_OUTPUTS", 1)
            text = text.replace("endmodule", (ROOT / "rvfi_monitor.svh").read_text() + "\nendmodule", 1)
        (work / source.name).write_text(text, newline="\n")
    for name in COMMON:
        shutil.copyfile(REPO / "core/monociclo" / (name + ".v"), work / (name + ".v"))
    shutil.copyfile(ROOT / "rvfi_wrapper.sv", work / "wrapper.sv")
    memory = (ROOT / "memorias.sv").read_text()
    # The real memory performs sign/zero extension before returning a read.
    before = "    assign RD = data;"
    pos = memory.rfind(before)
    memory = memory[:pos] + """    reg [M-1:0] value;
    always @* begin
        case (funct3)
            0: value = {{24{data[7]}},data[7:0]};
            1: value = {{16{data[15]}},data[15:0]};
            4: value = {24'b0,data[7:0]};
            5: value = {16'b0,data[15:0]};
            default: value = data;
        endcase
    end
    assign RD = value;""" + memory[pos + len(before):]
    (work / "memorias.sv").write_text(memory, newline="\n")
    inputs = sorted(p.name for p in work.iterdir() if p.suffix in (".v", ".sv"))
    config = """[options]
isa rv32i
solver yices
mode bmc

[depth]
insn 12
reg 1 12
pc_fwd 1 12
unique 1 5 12
causal 1 12

[defines]
`define RISCV_FORMAL_PMA_MAP uis_pma

[verilog-files]
""" + "\n".join("@basedir@/cores/uis/" + name for name in inputs) + "\n"
    (work / "checks.cfg").write_text(config, newline="\n")
    script = """cd /out/cores/uis
python3 ../../checks/genchecks.py
cd checks
for task in *.sby; do
    timeout 50 sby -f "$task" > "$task.log" 2>&1
done
for task in insn_*.sby; do
    cover="${task%.sby}_cover.sby"
    sed 's/mode bmc/mode cover/' "$task" > "$cover"
    timeout 50 sby -f "$cover" > "$cover.log" 2>&1
done
exit 0
"""
    (build / "run.sh").write_text(script, newline="\n")
    subprocess.run(["docker", "run", "--rm", "--network=none", "--entrypoint", "bash", "--mount",
                    f"type=bind,source={build},target=/out", "-w", "/out", IMAGE, "-lc", "bash run.sh"], check=True)
    rows = []
    for check in sorted((work / "checks").glob("*.sby")):
        result = check.with_suffix("") / "status"
        rows.append(dict(check=check.stem, status=result.read_text().split()[0] if result.exists() else "INCONCLUSIVE",
                         mode="cover" if check.stem.endswith("_cover") else "bmc",
                         check_cycle=12, depth=13))
    summary = dict(upstream=PIN, image=IMAGE, checks=rows,
                   source_hashes={p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                                  for p in work.glob("*") if p.suffix in (".v", ".sv", ".cfg")},
                   scope="Bounded RV32I semantics with abstract memory. Simulation evidence is recorded separately.")
    print(json.dumps(summary, indent=2), flush=True)
    (build / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n")
    if args.publish:
        target = ROOT / "Resultados"
        target.mkdir(exist_ok=True)
        shutil.copyfile(build / "resumen.json", target / "isa.json")
        with ZipFile(target / "isa.zip", "w", ZIP_DEFLATED) as archive:
            for path in work.rglob("*"):
                if path.is_file() and (path.suffix in (".log", ".vcd", ".cfg", ".sv", ".v", ".sby") or path.name in ("status", "logfile.txt")) and "/src/" not in path.as_posix():
                    archive.write(path, path.relative_to(build))
    raise SystemExit(int(not rows or any(r["status"] != "PASS" for r in rows)))


if __name__ == "__main__":
    main()

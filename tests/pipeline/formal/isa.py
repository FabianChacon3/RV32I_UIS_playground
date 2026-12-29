"""Build the passive RVFI adapter and run pinned upstream RV32I instruction checks."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from uuid import uuid4
from zipfile import ZipFile, ZIP_DEFLATED
from run import IMAGE, COMMON, ROOT, REPO

PIN = "c992aa61fdfe0846c5ed90324c596202a1c69b76"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    outputs = parser.add_mutually_exclusive_group()
    outputs.add_argument("--publish", action="store_true")
    outputs.add_argument("--output", type=Path)
    parser.add_argument("--depth", type=int, default=12, help="Cycle at which to check each property")
    parser.add_argument("--jobs", type=int, default=3, help="Number of solver tasks to run in parallel")
    parser.add_argument("--coherent-imem", action="store_true", help="Keep each fetched instruction word stable by address")
    parser.add_argument("--branch-fast", type=int, choices=(0,1,2), default=0)
    parser.add_argument("--fast-imem", action="store_true")
    parser.add_argument("--fast-dmem", action="store_true")
    args = parser.parse_args()
    if args.depth < 6:
        parser.error("--depth must be at least 6")
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    upstream = ROOT.parent / "build/riscv-formal"
    if not upstream.exists():
        upstream.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=upstream.parent) as temporary:
            checkout = Path(temporary) / "riscv-formal"
            subprocess.run(["git", "init", str(checkout)], check=True)
            stage_git = ["git", "-c", f"safe.directory={checkout.as_posix()}", "-C", str(checkout)]
            subprocess.run(stage_git + ["fetch", "--depth", "1", "https://github.com/YosysHQ/riscv-formal.git", PIN],
                           check=True)
            subprocess.run(stage_git + ["checkout", "--detach", "FETCH_HEAD"], check=True)
            checkout.rename(upstream)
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
    wrapper = (ROOT / "rvfi_wrapper.sv").read_text(encoding="utf-8")
    wrapper = wrapper.replace("RV32I_Pipe_IRQ dut(", f"RV32I_Pipe_IRQ #(.BRANCH_FAST({args.branch_fast}), .FAST_IMEM({int(args.fast_imem)}), .FAST_DMEM({int(args.fast_dmem)})) dut(")
    (work / "wrapper.sv").write_text(wrapper, encoding="utf-8", newline="\n")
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
    depth = args.depth
    config = f"""[options]
isa rv32i
solver yices
mode bmc

[depth]
insn {depth}
reg 1 {depth}
pc_fwd 1 {depth}
unique 1 5 {depth}
causal 1 {depth}

[defines]
`define RISCV_FORMAL_PMA_MAP uis_pma
"""
    if args.coherent_imem:
        config += f"`define COHERENT_IMEM\n`define IMEM_HISTORY {depth + 1}\n"
    config += """

[verilog-files]
""" + "\n".join("@basedir@/cores/uis/" + name for name in inputs) + "\n"
    (work / "checks.cfg").write_text(config, newline="\n")
    script = """set -e
cd /out/cores/uis
python3 ../../checks/genchecks.py
cd checks
for task in insn_*.sby; do
    cover="${task%.sby}_cover.sby"
    sed 's/mode bmc/mode cover/' "$task" > "$cover"
done
printf '%s\n' *.sby | xargs -P "$1" -n 1 bash -c 'timeout 120 sby -f "$1" > "$1.log" 2>&1 || true' _
"""
    (build / "run.sh").write_text(script, newline="\n")
    subprocess.run(["docker", "run", "--rm", "--network=none", "--entrypoint", "bash", "--mount",
                    f"type=bind,source={build},target=/out", "-w", "/out",
                    IMAGE, "-lc", f"bash run.sh {args.jobs}"], check=True)
    rows = []
    for check in sorted((work / "checks").glob("*.sby")):
        result = check.with_suffix("") / "status"
        rows.append(dict(check=check.stem, status=result.read_text().split()[0] if result.exists() else "INCONCLUSIVE",
                         mode="cover" if check.stem.endswith("_cover") else "bmc",
                         check_cycle=depth, depth=depth + 1))
    summary = dict(branch_fast=args.branch_fast, fast_imem=args.fast_imem, fast_dmem=args.fast_dmem, upstream=PIN, image=IMAGE, checks=rows,
                   source_hashes={p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                                  for p in work.glob("*") if p.suffix in (".v", ".sv", ".cfg")},
                   coherent_imem=args.coherent_imem,
                   scope="Bounded RV32I semantics with abstract memory. Simulation evidence is recorded separately.")
    print(json.dumps(summary, indent=2), flush=True)
    (build / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n")
    if (args.publish or args.output) and rows and all(row["status"] == "PASS" for row in rows):
        target = args.output or ROOT / "Resultados"
        target.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(build / "resumen.json", target / "isa.json")
        with ZipFile(target / "isa.zip", "w", ZIP_DEFLATED) as archive:
            for path in work.rglob("*"):
                if path.is_file() and (path.suffix in (".log", ".vcd", ".cfg", ".sv", ".v", ".sby") or path.name in ("status", "logfile.txt")) and "/src/" not in path.as_posix():
                    archive.write(path, path.relative_to(build))
    raise SystemExit(int(not rows or any(r["status"] != "PASS" for r in rows)))


if __name__ == "__main__":
    main()

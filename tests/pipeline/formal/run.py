"""Run reproducible formal safety tasks on the current RTL in the pinned EDA image."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from uuid import uuid4
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[2]
IMAGE = "hpretl/iic-osic-tools@sha256:b87b3f1af9ba72d9486466ea777cf4248e96e20d9dba76d67259bc185db3859c"
COMMON = "regfile ImmExt Main_decoder ALU_decoder alu_top zero_extend_comp shifter_top mux2_1 mux8_1_32 and32 or32 xor32".split()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true", help="Copy verified evidence into Resultados")
    parser.add_argument("--only", nargs="+", help="Run named tasks in an isolated directory")
    args = parser.parse_args()
    build = ROOT.parent / "build" / ("formal_" + uuid4().hex[:12])
    build.mkdir(parents=True)
    print(f"Run directory: {build}", flush=True)
    sources = list((REPO / "core/pipeline").glob("*.v"))
    sources += [REPO / "core/monociclo" / f"{name}.v" for name in COMMON]
    hashes = {}
    for source in sources:
        content = source.read_bytes()
        hashes[str(source.relative_to(REPO)).replace("\\", "/")] = hashlib.sha256(content).hexdigest()
        text = content.decode("utf-8")
        properties = {"RV32I_Pipe.v": "pipeline_properties.svh", "Machine_CSRS.v": "csr_properties.svh"}.get(source.name)
        if properties:
            text = text.replace("endmodule", (ROOT / properties).read_text() + "\nendmodule", 1)
        (build / source.name).write_text(text, encoding="utf-8", newline="\n")
    for source in ROOT.glob("*.sv"):
        shutil.copyfile(source, build / source.name)
    memory = (REPO / "core/monociclo/Data_memory.v").read_text()
    memory = memory.replace("endmodule", (ROOT / "memory_properties.svh").read_text() + "\nendmodule", 1)
    (build / "Data_memory.v").write_text(memory, newline="\n")
    files = [s.name for s in sources] + ["memorias.sv", "pipeline_top.sv"]
    tasks = [
        ("irq", "irq_formal", ["Machine_Interrupts.v", "unidades.sv"], "prove", 2),
        ("irq_cover", "irq_formal", ["Machine_Interrupts.v", "unidades.sv"], "cover", 2),
        ("hazards", "hazards_formal", ["Hazard_Unit.v", "unidades.sv"], "prove", 2),
        ("hazards_cover", "hazards_formal", ["Hazard_Unit.v", "unidades.sv"], "cover", 2),
        ("csr", "Machine_CSRS", ["Machine_CSRS.v"], "prove", 3),
        ("csr_cover", "Machine_CSRS", ["Machine_CSRS.v"], "cover", 3),
        ("ram", "Data_memory", ["Data_memory.v"], "prove", 5),
        ("ram_cover", "Data_memory", ["Data_memory.v"], "cover", 5),
        ("pipeline", "pipeline_formal", files, "prove", 12),
        ("pipeline_bmc", "pipeline_formal", files, "bmc", 24),
        ("pipeline_cover", "pipeline_formal", files, "cover", 32),
        ("irq_latency", "pipeline_formal", files, "prove", 12),
        ("irq_latency_cover", "pipeline_formal", files, "cover", 32),
    ]
    mutations = [
        ("mut_irq", "irq_formal", ["Machine_Interrupts.v", "unidades.sv"], "Machine_Interrupts.v",
         "{eligible[2], !(eligible[2] || eligible[0])}", "{eligible[2] && !eligible[0], !(eligible[2] || eligible[0])}"),
        ("mut_stall", "hazards_formal", ["Hazard_Unit.v", "unidades.sv"], "Hazard_Unit.v",
         "assign stall = loadE &&", "assign stall = 1'b0 && loadE &&"),
        ("mut_forward", "hazards_formal", ["Hazard_Unit.v", "unidades.sv"], "Hazard_Unit.v",
         "writeM && rdM != 0 && rdM == rs1E ?", "writeM && rdM != 0 && rdM == rs1E && !(writeW && rdW == rs1E) ?"),
        ("mut_flush", "pipeline_formal", files, "RV32I_Pipe.v",
         "pcF <= targetE;\n                validD <= 0;", "pcF <= targetE;\n                validD <= 1;"),
        ("mut_partial_store", "pipeline_formal", files, "RV32I_Pipe.v",
         "memWriteM && !faultM;", "memWriteM;"),
    ]
    for name, top, inputs, filename, before, after in mutations:
        source = (build / filename).read_text()
        assert source.count(before) == 1, name
        altered = name + ".v"
        (build / altered).write_text(source.replace(before, after), newline="\n")
        tasks.append((name, top, [altered if p == filename else p for p in inputs], "bmc", 12 if top == "pipeline_formal" else 2))
    for name, top, inputs, mode, depth in tasks:
        defines = "-D CSR_UNIT" if name.startswith("csr") else ""
        if name.startswith("irq_latency"):
            defines = "-D IRQ_LATENCY"
        config = (f"[options]\nmode {mode}\ndepth {depth}\ntimeout 90\n"
                  f"\n[engines]\nsmtbmc yices\n\n[script]\nread -formal -sv {defines} {' '.join(inputs)}\n"
                  f"prep -top {top}\n\n[files]\n" + "\n".join(inputs) + "\n")
        (build / (name + ".sby")).write_text(config, newline="\n")
    if args.only:
        names = set(args.only)
        assert names <= {task[0] for task in tasks}, names
        tasks = [task for task in tasks if task[0] in names]
    commands = ["yosys -V > versions.txt", "sby --version >> versions.txt", "yices-smt2 --version >> versions.txt"]
    commands += [f"sby -f {name}.sby > {name}.txt 2>&1" for name, *_ in tasks]
    commands.append("exit 0")
    (build / "run.sh").write_text("\n".join(commands) + "\n", newline="\n")
    subprocess.run(["docker", "run", "--rm", "--network=none", "--entrypoint", "bash",
                    "--mount", f"type=bind,source={build},target=/out", "-w", "/out",
                    IMAGE, "-lc", "bash run.sh"], check=True)
    rows = []
    for name, top, inputs, mode, depth in tasks:
        status_path = build / name / "status"
        status = status_path.read_text().split()[0] if status_path.exists() else "ERROR"
        expected = "FAIL" if name.startswith("mut_") else "PASS"
        rows.append(dict(tarea=name, modo=mode, profundidad=depth, resultado=status, esperado=expected))
        print(f"{name}: {status} (expected {expected})", flush=True)
    summary = dict(image=IMAGE, sources=hashes, tasks=rows,
                   versions=(build / "versions.txt").read_text(),
                   property_hashes={p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                                    for p in ROOT.glob("*.svh")},
                   scope="Control safety with unconstrained abstract read responses. RAM byte coherence is proved separately on the real memory.")
    (build / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    with (build / "resultados.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    if args.publish:
        target = ROOT / "Resultados"
        target.mkdir(exist_ok=True)
        for name in ("resumen.json", "resultados.csv", "versions.txt"):
            shutil.copyfile(build / name, target / name)
        with ZipFile(target / "evidencias.zip", "w", ZIP_DEFLATED) as archive:
            for path in build.rglob("*"):
                if path.is_file() and (path.suffix in (".vcd", ".txt", ".sby", ".sv", ".v") or path.name in ("status", "logfile.txt")):
                    if "/src/" not in path.as_posix():
                        archive.write(path, path.relative_to(build))
    raise SystemExit(int(any(row["resultado"] != row["esperado"] for row in rows)))


if __name__ == "__main__":
    main()

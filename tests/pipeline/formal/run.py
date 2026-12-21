"""Run reproducible formal safety tasks on the current RTL in the pinned EDA image."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
from uuid import uuid4
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[2]
IMAGE = "hpretl/iic-osic-tools@sha256:b87b3f1af9ba72d9486466ea777cf4248e96e20d9dba76d67259bc185db3859c"
COMMON = "regfile ImmExt Main_decoder ALU_decoder alu_top zero_extend_comp shifter_top mux2_1 mux8_1_32 and32 or32 xor32".split()
RVFI_WIDTHS = {
    "valid": 1, "order": 64, "insn": 32, "trap": 1, "halt": 1, "intr": 1, "mode": 2, "ixl": 2,
    "rs1_addr": 5, "rs2_addr": 5, "rs1_rdata": 32, "rs2_rdata": 32, "rd_addr": 5, "rd_wdata": 32,
    "pc_rdata": 32, "pc_wdata": 32, "mem_addr": 32, "mem_rmask": 4, "mem_wmask": 4,
    "mem_rdata": 32, "mem_wdata": 32,
}


def observe_writes(source):
    # Capture the actual destination enables in the temporary elaboration.
    ports = {
        "observedRegWrite": r"(\.WE\()([^()]*)(\), \.A1\()",
        "observedRamWrite": r"(\.WE\()([^()]*)(\), \.A\(aluM\))",
        "observedIoWrite": r"(if \()([^()]*)(\) READINGP1 <=)",
        "observedCsrWrite": r"(\.writeW\()([^()]*)(\), \.dataM\()",
        "observedTrapWrite": r"(\.trapW\()([^()]*)(\), \.interruptW\()",
    }
    declarations = []
    for name, pattern in ports.items():
        matches = list(re.finditer(pattern, source))
        if len(matches) != 1:
            raise ValueError(f"Expected one enable for {name}")
        match = matches[0]
        declarations.append(f"    wire {name} = {match[2]};")
        source = source[:match.start(2)] + name + source[match.end(2):]
    return source.replace("endmodule", "\n".join(declarations) + "\nendmodule", 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    outputs = parser.add_mutually_exclusive_group()
    outputs.add_argument("--publish", action="store_true", help="Copy verified evidence into Resultados")
    outputs.add_argument("--output", type=Path, help="Copy verified evidence into this local directory")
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
        if source.name == "RV32I_Pipe.v":
            text = observe_writes(text)
            text = text.replace(".RD1(raw1D), .RD2(raw2D)",
                                ".RD1(raw1D), .RD2(raw2D)\n`ifdef RVFI_RETIRE\n"
                                "        , .formalAddress(watchedRegister), .formalValue(watchedRegisterValue)\n`endif", 1)
            for monitor in ("instruction_properties.svh", "csr_instruction_properties.svh",
                            "pipeline_memory_properties.svh"):
                text = text.replace("endmodule", (ROOT / monitor).read_text() + "\nendmodule", 1)
            # RVFI is observed internally here. The ISA campaign exports the same monitor.
            rvfi = ["`ifdef RVFI_TRAPS"]
            rvfi.extend(f"    wire [{width-1}:0] rvfi_{name};" for name, width in RVFI_WIDTHS.items())
            rvfi.extend((ROOT / monitor).read_text() for monitor in
                        ("rvfi_monitor.svh", "rvfi_trap_properties.svh", "rvfi_retire_properties.svh"))
            rvfi += ["`endif", "endmodule"]
            text = text.replace("endmodule", "\n".join(rvfi), 1)
        if properties:
            text = text.replace("endmodule", (ROOT / properties).read_text() + "\nendmodule", 1)
        if source.name == "regfile.v":
            text = text.replace("RD1, RD2\n", "RD1, RD2\n`ifdef RVFI_RETIRE\n"
                                "    , input [4:0] formalAddress, output [31:0] formalValue\n`endif\n", 1)
            text = text.replace("endmodule", "`ifdef RVFI_RETIRE\n"
                                "    assign formalValue = r[formalAddress];\n`endif\nendmodule", 1)
        (build / source.name).write_text(text, encoding="utf-8", newline="\n")
    for source in ROOT.glob("*.sv"):
        shutil.copyfile(source, build / source.name)
    memory_path = REPO / "core/monociclo/Data_memory.v"
    hashes[memory_path.relative_to(REPO).as_posix()] = hashlib.sha256(memory_path.read_bytes()).hexdigest()
    memory = memory_path.read_text()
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
        ("instruction", "pipeline_formal", files, "prove", 12),
        ("instruction_cover", "pipeline_formal", files, "cover", 20),
        ("csr_instructions", "pipeline_formal", files, "prove", 12),
        ("csr_instructions_cover", "pipeline_formal", files, "cover", 16),
        ("rvfi_traps", "pipeline_formal", files, "prove", 12),
        ("rvfi_traps_cover", "pipeline_formal", files, "cover", 20),
        ("rvfi_retire", "pipeline_formal", files, "prove", 12),
        ("rvfi_retire_cover", "pipeline_formal", files, "cover", 20),
        ("irq_handler", "pipeline_formal", files, "prove", 12),
        ("irq_handler_cover", "pipeline_formal", files, "cover", 20),
        ("pipeline_dmem", "pipeline_formal", files + ["Data_memory.v"], "prove", 10),
        ("pipeline_dmem_cover", "pipeline_formal", files + ["Data_memory.v"], "cover", 16),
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
        ("mut_instruction_ram", "pipeline_formal", files, "RV32I_Pipe.v",
         "wire observedRamWrite = storeEnable && !ioM;", "wire observedRamWrite = active && memWriteM && !ioM;"),
        ("mut_instruction_csr", "pipeline_formal", files, "RV32I_Pipe.v",
         "wire observedCsrWrite = active && validW && csrWriteW;", "wire observedCsrWrite = active && csrWriteW;"),
        ("mut_rvfi_trap_pc", "pipeline_formal", files, "RV32I_Pipe.v",
         "rvfi_pc_wdata = rvfi_sync ? rvfi_vectorW : nextPcW;", "rvfi_pc_wdata = nextPcW;"),
        ("mut_rvfi_store_byte", "pipeline_formal", files, "RV32I_Pipe.v",
         "rvfi_mem_wdata = rvfi_storeW;", "rvfi_mem_wdata = rvfi_storeW << 8;"),
        ("mut_rvfi_operand", "pipeline_formal", files, "RV32I_Pipe.v",
         "rvfi_aM <= srcA;", "rvfi_aM <= operand1E;"),
        ("mut_rvfi_illegal_source", "pipeline_formal", files, "RV32I_Pipe.v",
         "wire rvfi_reads_operands = !rvfi_sync || (trapCauseW != 1 && trapCauseW != 2);",
         "wire rvfi_reads_operands = !rvfi_fetch_fault;"),
        ("mut_mret_restore", "pipeline_formal", files, "RV32I_Pipe.v",
         "1'b1, 3'b0, csrReadE[7], 3'b0", "1'b1, 3'b0, 1'b0, 3'b0"),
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
        if name.startswith(("instruction", "mut_instruction")):
            defines = "-D TRACK_INSTRUCTION"
        if name.startswith("csr_instructions") or name == "mut_mret_restore":
            defines = "-D CSR_INSTRUCTIONS"
        if name.startswith("rvfi_traps") or name == "mut_rvfi_trap_pc":
            defines = "-D RVFI_TRAPS"
        if name.startswith("rvfi_retire") or name in ("mut_rvfi_store_byte", "mut_rvfi_operand", "mut_rvfi_illegal_source"):
            defines = "-D RVFI_TRAPS -D RVFI_RETIRE"
        if name.startswith("irq_handler"):
            defines = "-D RVFI_TRAPS -D IRQ_HANDLER_LATENCY"
        if name.startswith("pipeline_dmem"):
            defines = "-D REAL_DATA_MEMORY"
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
    if (args.publish or args.output) and all(row["resultado"] == row["esperado"] for row in rows):
        target = args.output or ROOT / "Resultados"
        target.mkdir(parents=True, exist_ok=True)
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

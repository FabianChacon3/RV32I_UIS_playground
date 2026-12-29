"""Replay the three machine-event mutations in XSim using real memories."""
import argparse
import csv
import importlib.util
from pathlib import Path
import re
import sys
from uuid import uuid4
from zipfile import ZIP_DEFLATED, ZipFile

from run import MACHINE_MUTATIONS, ROOT

# The pipeline simulation runner imports the Spike runner with the same name.
sys.modules.pop("run", None)
sys.path.insert(0, str(ROOT.parent))
spec = importlib.util.spec_from_file_location("pipeline_regression", ROOT.parent / "run.py")
regression = importlib.util.module_from_spec(spec)
spec.loader.exec_module(regression)
from memoria_irq import campaign


def altered_sources(sources, name, work):
    filename, before, after = MACHINE_MUTATIONS[name]
    source = next(path for path in sources if path.name == filename)
    text = source.read_text(encoding="utf-8")
    if text.count(before) != 1:
        raise RuntimeError(f"Mutation target is missing or ambiguous: {name}")
    altered = work / filename
    altered.write_text(text.replace(before, after), encoding="utf-8", newline="\n")
    return [altered if path == source else path for path in sources]


def replay_pipeline(build, name, mutation, toolchain, sources, memories):
    case = build / name
    case.mkdir()
    if name in campaign.MEMORY:
        number = list(campaign.MEMORY).index(name) + 1
        symbols = campaign.build_case(case, toolchain, regression.run, name, "memoria.S", [f"-DCASE_ID={number}"])
        stimulus = f"{name} {symbols['fault_pc']:x} 0 0 1"
    else:
        pending, mask, enabled, causes, hold = campaign.INTERRUPTS[name]
        symbols = campaign.build_case(case, toolchain, regression.run, name, "interrupciones.S",
                                      [f"-DIRQ_MASK={mask}", f"-DGLOBAL_IRQ={int(enabled)}",
                                       f"-DIRQ_COUNT={len(causes)}", "-DENABLE_SOURCE_LAST=0"])
        stimulus = f"{name} {symbols['boundary']:x} 1 {pending:x} {hold}"

    results = []
    for variant in ("actual", mutation):
        work = case / variant
        work.mkdir()
        (work / "cases.txt").write_text(f"1\n{stimulus}\n", encoding="ascii")
        inputs = sources if variant == "actual" else altered_sources(sources, mutation, work)
        transcript = regression.simulate("tb_memoria_irq", inputs, campaign.ROOT / "tb_memoria_irq.sv", work,
                                        memories, wave_signals=campaign.SIGNALS, wave_duration="5 us")
        observations = [dict(zip(campaign.OBSERVED, line.split(",")[1:], strict=True))
                        for line in transcript.splitlines() if line.startswith("OBS,")]
        if len(observations) != 1 or "MEM_IRQ_SIM_COMPLETE cases=1" not in transcript:
            raise RuntimeError(f"Incomplete simulation: {work}")
        events = campaign.read_rows(work / "traps.csv")
        if len(events) != 1:
            raise RuntimeError(f"Expected exactly one trap: {work}")
        if name in campaign.MEMORY:
            failures, _ = campaign.validate_memory(name, symbols, observations[0], events,
                                                    campaign.read_rows(work / "ciclos.csv"), None)
            expected = f"{campaign.MEMORY[name][1]:08x}"
            observed = events[0]["mtval"]
            field = "mtval"
            required_failure = "trap_preciso"
        else:
            failures, _ = campaign.validate_irq(name, symbols["boundary"], observations[0], events,
                                                campaign.read_rows(work / "firmas_irq.csv"))
            expected = f"{symbols['boundary']:08x}"
            observed = events[0]["mepc"]
            field = "mepc"
            required_failure = "secuencia_irq"
        matched = not failures if variant == "actual" else required_failure in failures and observed != expected
        if not matched:
            raise RuntimeError(f"Unexpected validation result: {work}: {failures}, {field}={observed}")
        results.append(dict(escenario=name, variante=variant, campo=field, esperado=expected, observado=observed,
                            veredicto="FAIL" if failures else "PASS", discrepancias=" ".join(failures)))
    return results


def replay_imem(build, sources, memories):
    mutation = "mut_imem_alias"
    case = build / "imem_fuera_mapa"
    case.mkdir()
    sources = [path for path in sources if path.name in ("Instruction_memory.v", "My_memory.v")]
    results = []
    for variant in ("actual", mutation):
        work = case / variant
        work.mkdir()
        inputs = sources if variant == "actual" else altered_sources(sources, mutation, work)
        transcript = regression.simulate("tb_imem_alias", inputs, ROOT / "tb_imem_alias.sv", work, memories,
                                        wave_signals="clk we address data read_data", wave_duration="200 ns")
        observed = re.search(r"^IMEM_OBS,([0-9a-fA-F]{8})$", transcript, re.M)
        expected = "11223344"
        if observed is None or observed[1].lower() != (expected if variant == "actual" else "00000080"):
            raise RuntimeError(f"Unexpected IMEM result: {work}")
        results.append(dict(escenario=case.name, variante=variant, campo="palabra_0", esperado=expected,
                            observado=observed[1].lower(), veredicto="PASS" if variant == "actual" else "FAIL",
                            discrepancias="" if variant == "actual" else "escritura_fuera_mapa"))
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    args = parser.parse_args()
    build = ROOT.parent / "build" / ("replay_" + uuid4().hex[:12])
    build.mkdir(parents=True)
    print(f"Run directory: {build}", flush=True)
    sources = regression.active_sources()
    memories = sorted((ROOT.parent / "memoria").glob("*.mem"))
    rows = replay_pipeline(build, "sw_mmio_a_ram", "mut_fault_address", args.toolchain, sources, memories)
    rows += replay_pipeline(build, "irq_externa", "mut_irq_csr_bypass", args.toolchain, sources, memories)
    rows += replay_imem(build, sources, memories)
    target = args.output or build
    target.mkdir(parents=True, exist_ok=True)
    with (target / "reproduccion.csv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    with ZipFile(target / "reproduccion.zip", "w", ZIP_DEFLATED) as archive:
        for path in build.rglob("*"):
            if path.is_file() and path.suffix in (".elf", ".csv", ".txt", ".v", ".wdb", ".tcl", ".mem"):
                if path.name not in {memory.name for memory in memories} and "xsim.dir" not in path.parts:
                    archive.write(path, path.relative_to(build))
    for row in rows:
        print(f"{row['variante']} {row['escenario']}: {row['campo']}={row['observado']} {row['veredicto']}")


if __name__ == "__main__":
    main()

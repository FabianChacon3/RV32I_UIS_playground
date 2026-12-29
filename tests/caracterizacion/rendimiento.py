"""Measure both existing RV32I designs on the same 66 validated ELF files."""
import argparse
import csv
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import struct
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
PIPE = REPO / "tests/pipeline"
MONO = REPO / "tests/riscv"
REFERENCE = PIPE / "formal/Resultados/fase5/simulacion"
sys.path.insert(0, str(PIPE))
spec = importlib.util.spec_from_file_location("pipeline_runner", PIPE / "run.py")
pipeline = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pipeline)
from compare import compare, rtl_trace, spike_trace


def sha(data):
    return hashlib.sha256(data).hexdigest()


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def prepare(work, toolchain, source):
    names = list(source["elf_sha256"])
    build = work / "build"
    build.mkdir()
    references = {}
    with (zipfile.ZipFile(REFERENCE / "trazas.zip") as traces,
          zipfile.ZipFile(REFERENCE / "evidencias_ibex.zip") as ibex,
          zipfile.ZipFile(MONO / "artefactos_rv32i.zip") as isa):
        for name in names:
            if name.startswith("micro_"):
                elf = ibex.read(f"{name}/programa.elf")
            elif name == "hazards" or name.startswith("stress_"):
                elf = traces.read(f"elf/{name}.elf")
            else:
                elf = isa.read(f"build/{name}.elf")
            if sha(elf) != source["elf_sha256"][name]:
                raise RuntimeError(f"ELF changed: {name}")
            references[name] = spike_trace(traces.read(f"spike/{name}.log").decode())
            (build / f"{name}.elf").write_bytes(elf)
            binary = build / f"{name}.bin"
            pipeline.run([toolchain / "riscv64-unknown-elf-objcopy.exe", "-O", "binary",
                          build / f"{name}.elf", binary], build, build / "objcopy.txt")
            image = binary.read_bytes()
            if not image or len(image) >= 0xf000:
                raise RuntimeError(f"Invalid image: {name}")
            words = struct.unpack("<16384I", image.ljust(65536, b"\0"))
            (build / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")
    return names, references


def measure(work, names, references, toolchain, sync_memory=False, block_mono=False):
    build = work / "build"
    mono = work / "xsim_mono"
    pipe = build / "xsim"
    manifest = f"{len(names)}\n" + "\n".join(names) + "\n"
    memories = sorted((PIPE / "memoria").glob("*.mem"))
    for directory in (mono, pipe):
        directory.mkdir()
        (directory / "tests.txt").write_text(manifest, encoding="ascii")
    print("XSim: monociclo, 66 programas", flush=True)
    defines = ("OPT_SYNC_MEMORY",) if sync_memory else ()
    mono_defines = defines + (("OPT_MONO_BRAM",) if block_mono else ())
    mono_log = pipeline.simulate("tb_riscv_tests", sorted((REPO / "core/monociclo").glob("*.v")),
                                 MONO / "tb_riscv_tests.sv", mono, memories, defines=mono_defines, plusargs=("TRACE",))
    if f"SUITE_PASS tests={len(names)} executions={2*len(names)}" not in mono_log:
        raise RuntimeError("Incomplete monocycle suite")
    mono_cycles = dict((name, int(cycles)) for name, cycles in re.findall(
        r"TEST_PASS rv32ui-(\S+) core=PASS loader=PASS cycles=(\d+)", mono_log))
    print("XSim: pipeline, 66 programas", flush=True)
    pipe_log = pipeline.simulate("tb_pipeline", pipeline.active_sources(), PIPE / "tb_pipeline.sv",
                                 pipe, memories, defines=defines, plusargs=("retire_cycles",))
    if f"PIPE_SUITE_PASS programs={len(names)}" not in pipe_log:
        raise RuntimeError("Incomplete pipeline suite")
    pipe_counts = {name: tuple(map(int, counters)) for name, *counters in re.findall(
        r"PIPE_PASS (\S+) cycles=(\d+) retired=(\d+) stalls=(\d+) redirects=(\d+)", pipe_log)}
    rows, micro = [], []
    for name in names:
        actual = rtl_trace(mono / f"core_{name}.csv")
        count = compare(actual, references[name])
        compare(rtl_trace(mono / f"loader_{name}.csv"), references[name])
        compare(rtl_trace(pipe / f"{name}.csv"), references[name])
        elapsed, retired, stalls, redirects = pipe_counts[name]
        expected_mono = count + (sum(event["mem_kind"] == 1 for event in actual) if block_mono else 0)
        if mono_cycles[name] != expected_mono or retired != count or elapsed != count + 4 + stalls + 2*redirects:
            raise RuntimeError(f"Inconsistent cycle accounting: {name}")
        with (mono / f"core_{name}_cycles.csv").open(newline="", encoding="ascii") as stream:
            mono_timing = [int(row["cycle"]) for row in csv.DictReader(stream)]
        if len(mono_timing) != count or mono_timing[-1] != expected_mono or any(
                a >= b for a, b in zip(mono_timing, mono_timing[1:])):
            raise RuntimeError(f"Invalid monocycle timing trace: {name}")
        with (pipe / f"{name}_cycles.csv").open(newline="", encoding="ascii") as stream:
            cycles = [{key: int(value) for key, value in row.items()} for row in csv.DictReader(stream)]
        if len(cycles) != count or cycles[-1]["cycle"] != elapsed or any(
                first["cycle"] >= second["cycle"] for first, second in zip(cycles, cycles[1:])):
            raise RuntimeError(f"Invalid pipeline cycle trace: {name}")
        category = "microbenchmark" if name.startswith("micro_") else "dirigido" if name == "hazards" else "semilla" if name.startswith("stress_") else "riscv-tests"
        rows.append(dict(programa=name, grupo=category, retiros=count, ciclos_monociclo=expected_mono,
                         ciclos_pipeline=elapsed, cpi_monociclo=round(expected_mono/count, 6), cpi_pipeline=round(elapsed/count, 6),
                         burbujas_carga=stalls, redirecciones=redirects, resultado="PASS"))
        if category == "microbenchmark":
            symbols = pipeline.run([toolchain / "riscv64-unknown-elf-nm.exe", "--defined-only",
                                    build / f"{name}.elf"], build, build / f"{name}_nm.txt")
            addresses = dict((label, int(address, 16)) for address, label in re.findall(
                r"^([0-9a-f]+) \w measure_(begin|end)$", symbols, re.M))
            pcs = [event["pc"] for event in actual]
            if set(addresses) != {"begin", "end"} or any(pcs.count(pc) != 1 for pc in addresses.values()):
                raise RuntimeError(f"Measurement markers not unique: {name}")
            first, last = pcs.index(addresses["begin"]), pcs.index(addresses["end"])
            retired = last - first
            mono_interval = mono_timing[last] - mono_timing[first]
            interval = {key: cycles[last][key] - cycles[first][key] for key in cycles[first]}
            # Events in D/E can precede the first retirement mark. The full
            # program accounts for every bubble; only cycles define this window.
            if retired <= 0 or interval["cycle"] < retired or min(interval.values()) < 0:
                raise RuntimeError(f"Invalid measurement window: {name}")
            micro.append(dict(programa=name, retiros=retired, ciclos_monociclo=mono_interval,
                              ciclos_pipeline=interval["cycle"], cpi_monociclo=round(mono_interval/retired, 6),
                              cpi_pipeline=round(interval["cycle"]/retired, 6),
                              burbujas_carga=interval["load_hazard"], redirecciones=interval["redirects"]))
    return rows, micro, mono, pipe


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    parser.add_argument("--sync-memory", action="store_true")
    parser.add_argument("--block-mono", action="store_true", help="Use synchronous DMEM in the monocycle tops; loads take two cycles")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.block_mono and not args.sync_memory:
        parser.error("--block-mono requires --sync-memory")
    destination = args.output or ROOT / "Resultados"
    destination.mkdir(parents=True, exist_ok=True)
    source = json.loads((REFERENCE / "resumen.json").read_text())
    ibex = json.loads((REFERENCE / "resumen_ibex.json").read_text())
    if (source["result"] != "PASS" or len(source["elf_sha256"]) != 66 or
            sha((REFERENCE / "trazas.zip").read_bytes()) != source["traces_sha256"] or
            sha((REFERENCE / "evidencias_ibex.zip").read_bytes()) != ibex["evidence_sha256"]):
        raise RuntimeError("Reference evidence is incomplete or altered")
    build = PIPE / "build/caracterizacion"
    build.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="rendimiento_", dir=build) as temporary:
        work = Path(temporary)
        names, references = prepare(work, args.toolchain, source)
        rows, micro, mono, pipe = measure(work, names, references, args.toolchain, args.sync_memory, args.block_mono)
        write_csv(destination / "programas.csv", rows)
        write_csv(destination / "microbenchmarks.csv", micro)
        with zipfile.ZipFile(destination / "rendimiento.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for directory in (mono, pipe):
                for path in sorted(directory.iterdir()):
                    if path.is_file() and path.suffix in (".csv", ".txt"):
                        archive.write(path, ("monociclo/" if directory == mono else "pipeline/") + path.name)
            for path in (work / "build").glob("*_nm.txt"):
                archive.write(path, f"simbolos/{path.name}")
    sources = sorted((REPO / "core").glob("*/*.v")) + [MONO / "tb_riscv_tests.sv", PIPE / "tb_pipeline.sv", ROOT / "rendimiento.py"]
    summary = dict(resultado="PASS", sync_memory=args.sync_memory, block_mono=args.block_mono, programas=len(rows), retiros_por_core=sum(row["retiros"] for row in rows),
                   ciclos_monociclo=sum(row["ciclos_monociclo"] for row in rows),
                   ciclos_pipeline=sum(row["ciclos_pipeline"] for row in rows),
                   elf_sha256=source["elf_sha256"], sha256={path.relative_to(REPO).as_posix(): sha(path.read_bytes()) for path in sources},
                   referencia_spike_sha256=source["traces_sha256"], evidencia_sha256=sha((destination / "rendimiento.zip").read_bytes()))
    (destination / "rendimiento.json").write_text(json.dumps(summary, indent=2)+"\n", encoding="utf-8")
    print(f"PASS: {len(rows)} programas, {summary['retiros_por_core']} retiros por core", flush=True)


if __name__ == "__main__":
    main()

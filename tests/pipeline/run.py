"""Build and simulate the RV32I pipeline, then compare its retirements with Spike."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
from uuid import uuid4
import zipfile

from excepciones import campaign as exception_campaign
from ibex import campaign as ibex_campaign
from memoria_irq import campaign as memory_irq_campaign
from stress import BLOCKS, SEEDS, program

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
BUILD = ROOT / "build"
RESULTS = ROOT / "Resultados"
MONO = ROOT.parent / "riscv"
SPIKE = ROOT.parent / "spike"
HISTORICAL = REPO / "docs/historico/pipeline"
COMMON = ["Instruction_memory", "My_memory", "Data_memory", "regfile", "ImmExt",
          "Main_decoder", "ALU_decoder", "alu_top", "zero_extend_comp", "shifter_top",
          "mux2_1", "mux8_1_32", "and32", "or32", "xor32"]
sys.path.insert(0, str(SPIKE))
from compare import compare, rtl_trace, spike_trace
from run import IMAGE, PIN


def sha(data):
    return hashlib.sha256(data).hexdigest()


def run(args, cwd, log, timeout=180):
    with log.open("w", encoding="utf-8") as output:
        result = subprocess.run([str(arg) for arg in args], cwd=cwd, stdout=output,
                                stderr=subprocess.STDOUT, timeout=timeout)
    text = log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or re.search(r"^\s*(?:ERROR:|Fatal:|FATAL_ERROR:)", text, re.M):
        raise RuntimeError(f"{log}\n{text[-4000:]}")
    return text


def simulate(top, sources, bench, work, memories, *, defines=(), wave_signals="",
             wave_duration="10 us", plusargs=()):
    work.mkdir(parents=True, exist_ok=True)
    tools = {name: shutil.which(name) for name in ("xvlog", "xelab", "xsim")}
    if not all(tools.values()):
        raise RuntimeError("Add the Vivado bin directory to PATH")
    for path in memories:
        shutil.copyfile(path, work / path.name)
    run([tools["xvlog"], *sources], work, work / "compile.txt")
    flags = [flag for define in defines for flag in ("-d", define)]
    run([tools["xvlog"], "-sv", *flags, bench], work, work / "compile_bench.txt")
    run([tools["xelab"], top, "-s", top, "-debug", "typical"], work, work / "elaborate.txt")
    args = ["-runall"]
    if wave_signals:
        paths = " ".join(f"/{top}/{signal}" for signal in wave_signals.split())
        (work / "waves.tcl").write_text(f"log_wave {{{paths}}}\nrun {wave_duration}\nquit\n", encoding="ascii")
        args = ["-tclbatch", "waves.tcl", "-wdb", "ondas.wdb"]
    for value in plusargs:
        args.extend(("-testplusarg", value))
    return run([tools["xsim"], top, *args], work, work / "simulate.txt")


def active_sources():
    return ([REPO / f"core/monociclo/{name}.v" for name in COMMON]
            + sorted((REPO / "core/pipeline").glob("*.v")))


def audit(build):
    bench = REPO / "docs/auditoria/pipeline/tb_auditoria.sv"
    memories = sorted((ROOT / "memoria").glob("*.mem"))
    signals = ("clk reset loading pcF instructionD operandD baseE stall redirect targetE zeroE "
               "sourceE aluE forwardM storeE addressM readM storeM writeW rdW resultW pins")
    configurations = [("original", sorted(HISTORICAL.glob("*.v")), ("AUDIT_HISTORICO",)),
                      ("actual", active_sources(), ())]
    checks = {}
    for name, sources, defines in configurations:
        work = build / name
        transcript = simulate("tb_auditoria_pipeline", sources, bench, work, memories,
                              defines=defines, wave_signals=signals)
        summary = re.search(r"^AUDIT_COMPLETE cases=(\d+) failed_cases=(\d+) checks=(\d+) failed=(\d+)$",
                            transcript, re.M)
        rows = [line.split(",")[1:] for line in transcript.splitlines() if line.startswith("CHECK,")]
        steps = [line.split(",")[1:] for line in transcript.splitlines() if line.startswith("STEP,")]
        if not summary or not (work / "ondas.wdb").stat().st_size:
            raise RuntimeError(f"Incomplete audit or missing waves: {work}")
        cases, failed_cases, total, failed = map(int, summary.groups())
        if (len(rows) != total or len({row[0] for row in rows}) != cases or not steps
                or sum(row[-1] == "FAIL" for row in rows) != failed
                or len({row[0] for row in rows if row[-1] == "FAIL"}) != failed_cases):
            raise RuntimeError(f"Inconsistent audit totals: {work}")
        for filename, columns, data in (
            ("comprobaciones.csv", "escenario control ciclo ns esperado obtenido veredicto", rows),
            ("ciclos.csv", "escenario ciclo ns reset carga pcF instrD operandoD baseE stall redirect "
             "destinoE zeroE fuenteE aluE forwardM storeE direccionM lecturaM storeM writeW rdW valorW", steps),
        ):
            with (work / filename).open("w", encoding="utf-8", newline="") as stream:
                writer = csv.writer(stream)
                writer.writerow(columns.split())
                writer.writerows(data)
        checks[name] = rows
        print(f"{name}: {summary.group(0)}", flush=True)

    if ([row[:3] + [row[4]] for row in checks["original"]]
            != [row[:3] + [row[4]] for row in checks["actual"]]):
        raise RuntimeError("Audit configurations ran different checks")
    if not any(row[-1] == "FAIL" for row in checks["original"]):
        raise RuntimeError("Historical defects were not reproduced")
    if any(row[-1] == "FAIL" for row in checks["actual"]):
        raise RuntimeError(f"The active RTL failed the audit: {build / 'actual/comprobaciones.csv'}")


def negative_checks(sources, build, memories):
    mutations = [
        ("no_flush", "RV32I_Pipe.v", "pcF <= targetE;\n                validD <= 0;",
         "pcF <= targetE;\n                validD <= 1;", "ASSERT redirect did not flush"),
        ("no_load_stall", "Hazard_Unit.v", "assign stall = loadE &&",
         "assign stall = 1'b0 && loadE &&", "ASSERT load-use decision"),
        ("old_value_priority", "Hazard_Unit.v", "writeM && rdM != 0 && rdM == rs1E ?",
         "writeM && rdM != 0 && rdM == rs1E && !(writeW && rdW == rs1E) ?",
         "ASSERT forwarding rs1"),
    ]
    evidence = {}
    for name, filename, before, after, expected in mutations:
        work = build / name
        work.mkdir()
        original = next(path for path in sources if path.name == filename)
        source = original.read_text()
        if source.count(before) != 1:
            raise RuntimeError(f"Mutation site changed: {name}")
        modified = work / filename
        modified.write_text(source.replace(before, after))
        (work / "tests.txt").write_text("1\nhazards\n", encoding="ascii")
        try:
            simulate("tb_pipeline", [modified if p == original else p for p in sources],
                     ROOT / "tb_pipeline.sv", work, memories)
        except RuntimeError:
            log = work / "simulate.txt"
            if log.exists():
                match = next((line for line in log.read_text(errors="replace").splitlines()
                              if line.startswith("Fatal:") and expected in line), None)
                if match:
                    evidence[name] = match
                    print(f"MUTATION_DETECTED {name} {match}", flush=True)
                    continue
            raise
        raise RuntimeError(f"Mutation escaped detection: {name}")
    return evidence


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--baseline", action="store_true", help="Reproduce the initial two-symptom test")
    mode.add_argument("--audit", action="store_true", help="Run the same diagnostic on archived and active RTL")
    mode.add_argument("--audit-exceptions", action="store_true", help="Audit precise exception behavior against Spike")
    mode.add_argument("--audit-memory-irq", action="store_true", help="Audit memory access faults and machine IRQs")
    mode.add_argument("--seed", type=int, help="Replay one stress seed in an isolated output directory")
    mode.add_argument("--ibex", action="store_true", help="Compare architectural traces and isolated benchmarks with Ibex")
    mode.add_argument("--ibex-setup", action="store_true", help="Fetch the pinned reference code and Verilator container")
    parser.add_argument("--ibex-source", type=Path, default=BUILD / "ibex-ref/src",
                        help="Path to an unmodified Ibex v2.1.0 checkout")
    parser.add_argument("--ibex-image", default=ibex_campaign.IMAGE, help="Container for the Ibex Verilator run")
    parser.add_argument("--negative-checks", action="store_true",
                        help="Confirm that three isolated RTL mutations trigger the expected checks")
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    args = parser.parse_args()
    BUILD.mkdir(exist_ok=True)
    build = BUILD / f"pipeline_{uuid4().hex[:12]}"
    build.mkdir()
    if args.audit:
        print(f"Run directory: {build}", flush=True)
        audit(build)
        return
    if args.audit_exceptions:
        print(f"Run directory: {build}", flush=True)
        failed = exception_campaign.audit(build, args.toolchain, active_sources(), run, simulate,
                                          spike_trace, IMAGE, PIN)
        sys.exit(int(failed != 0))
    if args.audit_memory_irq:
        print(f"Run directory: {build}", flush=True)
        failed = memory_irq_campaign.audit(build, args.toolchain, active_sources(), run, simulate,
                                           spike_trace, IMAGE, PIN)
        sys.exit(int(failed != 0))
    if args.ibex_setup:
        ibex_campaign.setup(BUILD / "ibex-ref", args.ibex_image, build, run)
        print(f"Ibex reference ready in {BUILD / 'ibex-ref'}")
        return
    if args.baseline:
        text = simulate("tb_baseline", sorted(HISTORICAL.glob("*.v")), ROOT / "tb_baseline.v",
                        build / "baseline", sorted((ROOT / "memoria").glob("*.mem")))
        if "BASELINE_FAILURE_REPRODUCED" not in text:
            raise RuntimeError("The baseline bench did not reproduce the failure")
        print(next(line for line in text.splitlines() if line.startswith("BASELINE x2=")))
        return

    results = RESULTS if args.seed is None and not args.ibex else build
    results.mkdir(exist_ok=True)
    print(f"Run directory: {build}", flush=True)
    work = build / "xsim"
    work.mkdir(exist_ok=True)
    manifest = json.loads((MONO / "Resultados/resumen.json").read_text(encoding="utf-8"))
    seeds = SEEDS if args.seed is None else (args.seed,)
    upstream = manifest["tests"] if args.seed is None else []
    generated = {f"stress_{seed & 0xffffffff:08x}": seed for seed in seeds}
    benchmarks = ibex_campaign.BENCHMARKS if args.ibex else {}
    names = ["hazards", *upstream, *generated, *benchmarks]
    (work / "tests.txt").write_text(f"{len(names)}\n" + "\n".join(names) + "\n", encoding="ascii")
    gcc = args.toolchain / "riscv64-unknown-elf-gcc.exe"
    objcopy = args.toolchain / "riscv64-unknown-elf-objcopy.exe"
    with zipfile.ZipFile(MONO / "artefactos_rv32i.zip") as archive:
        for name in upstream:
            elf = archive.read(f"build/{name}.elf")
            if sha(elf) != manifest["elf_sha256"][name]:
                raise RuntimeError(f"Archived ELF differs from the monocycle manifest: {name}")
            (build / f"{name}.elf").write_bytes(elf)
    assembly = {"hazards": ROOT / "hazards.S"}
    for name, seed in generated.items():
        assembly[name] = build / f"{name}.S"
        assembly[name].write_text(program(seed), encoding="ascii")
    for name, source in (assembly | dict.fromkeys(benchmarks, ibex_campaign.ROOT / "benchmark.S")).items():
        defines = [f"-DBENCH_ID={benchmarks[name]}"] if name in benchmarks else []
        run([gcc, "-march=rv32i", "-mabi=ilp32", "-mno-relax", "-nostdlib", "-static",
             "-I", MONO / "env", "-T", MONO / "env/link.ld", "-Wl,--no-relax,--build-id=none",
             *defines, source, "-o", build / f"{name}.elf"], build, build / f"{name}_compile.txt")
    for name in names:
        binary = build / f"{name}.bin"
        run([objcopy, "-O", "binary", build / f"{name}.elf", binary], build, build / "objcopy.txt")
        image = binary.read_bytes()
        if not image or len(image) >= 0xf000:
            raise RuntimeError(f"Image exceeds the program map: {name}")
        words = struct.unpack("<16384I", image.ljust(65536, b"\0"))
        (build / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")

    sources = active_sources()
    memories = sorted((REPO / "docs/historico/monociclo/Simu").glob("*.mem"))
    print("XSim: ISA programs, directed hazards and seeded stress", flush=True)
    text = simulate("tb_pipeline", sources, ROOT / "tb_pipeline.sv", work, memories,
                    plusargs=("retire_cycles",) if args.ibex else ())
    if (f"PIPE_SUITE_PASS programs={len(names)}" not in text or "PIPE_IO_PASS" not in text
            or not all(f"PIPE_CANCEL_PASS reset={value}" in text for value in (0, 1))):
        raise RuntimeError("Pipeline simulation did not report all terminal markers")
    properties = re.search(r"PIPE_ASSERTIONS monitored=(\d+) holds=(\d+) flushes=(\d+)", text)
    if not properties or not all(int(n) for n in properties.groups()):
        raise RuntimeError("The pipeline transition monitors were not exercised")
    counts = dict(zip(("monitored", "holds", "flushes"), map(int, properties.groups())))
    cover = {key: int(value) for key, value in re.findall(
        r"(\w+)=(\d+)", " ".join(re.findall(r"^PIPE_COVER (.*)$", text, re.M)))}
    bins = {"load_alu", "load_store_address", "load_store_data", "load_branch", "load_jalr",
            "m_rs1", "m_rs2", "w_rs1", "w_rs2", "m_priority", "branch_not_taken", "branch_taken",
            "backward", "discard_store", "discard_write", "cancel_busy"}
    if cover.keys() != bins or (args.seed is None and any(value == 0 for value in cover.values())):
        raise RuntimeError(f"Missing required hazard coverage: {cover}")
    metrics = {name: tuple(map(int, (cycles, retired, stalls, redirects)))
               for name, cycles, retired, stalls, redirects in re.findall(
                   r"^PIPE_PASS (\w+) cycles=(\d+) retired=(\d+) stalls=(\d+) redirects=(\d+)", text, re.M)}
    if set(metrics) != set(names):
        raise RuntimeError("Missing pipeline measurements")

    if args.ibex:
        print("Verilator: Ibex with and without the writeback stage", flush=True)
        ibex_campaign.simulate_ibex(build, args.ibex_source.resolve(), BUILD / "ibex-ref",
                                    args.ibex_image, names, run)

    docker = ["docker", "run", "--rm", "--network=none"]
    revision = subprocess.check_output([*docker, "--entrypoint", "git", IMAGE,
                                        "-C", "/src", "rev-parse", "HEAD"], text=True, timeout=60).strip()
    if revision != PIN:
        raise RuntimeError(f"Unexpected Spike revision: {revision}")
    subprocess.run([*docker, "--entrypoint", "git", IMAGE, "-C", "/src", "diff", "--exit-code"],
                   check=True, timeout=60)
    mount = f"type=bind,source={build},target=/programs,readonly"
    rows = []
    ibex_rows, micro_rows = [], []
    for name in names:
        rtl = rtl_trace(work / f"{name}.csv")
        cycles, retired, stalls, redirects = metrics[name]
        if len(rtl) != retired:
            raise RuntimeError(f"Trace/retirement count mismatch: {name}")
        log = build / f"spike_{name}.log"
        reference = run([*docker, "--mount", mount, IMAGE, "--isa=RV32I_zicclsm", "--priv=m",
                         "-m0:65536", "--pc=0", "--disable-dtb", "--no-dm", "--log-commits",
                         f"--instructions={retired + 1}", f"/programs/{name}.elf"], build, log)
        golden = spike_trace(reference)
        try:
            compare(rtl, golden)
        except ValueError as error:
            raise RuntimeError(f"First difference in {name}: {error}") from error
        if args.ibex:
            traces = {"uis": rtl}
            for core in ibex_campaign.CORES[1:]:
                trace = rtl_trace(build / "ibex" / name / f"{core}.csv")
                try:
                    compare(trace, golden)
                except ValueError as error:
                    raise RuntimeError(f"First difference in {core}/{name}: {error}") from error
                traces[core] = trace
            ibex_rows.append(dict(program=name, retired=retired, uis="PASS", ibex2="PASS", ibex3="PASS"))
            if name in benchmarks:
                nm = args.toolchain / "riscv64-unknown-elf-nm.exe"
                micro_rows.extend(ibex_campaign.measurements(build, name, traces, nm, run))
        rows.append(dict(program=name, seed=generated.get(name), cycles=cycles, retired=retired, stalls=stalls,
                         redirects=redirects, cpi=round(cycles / retired, 6), result="PASS"))
        print(f"DIFF_PASS {name} cycles={cycles} retired={retired} CPI={cycles / retired:.3f}", flush=True)

    mutations = negative_checks(sources, build, memories) if args.negative_checks else {}
    if args.ibex:
        ibex_campaign.write_evidence(build, ibex_rows, micro_rows, names, sha)
        print(f"IBEX_COMPARISON_PASS programs={len(ibex_rows)} cores=3 benchmarks={len(benchmarks)}", flush=True)
    (results / "xsim.log").write_text(text, encoding="utf-8")
    with (results / "resultados.csv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    with zipfile.ZipFile(results / "trazas.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name in names:
            archive.write(work / f"{name}.csv", f"rtl/{name}.csv")
            archive.write(build / f"spike_{name}.log", f"spike/{name}.log")
        for name, source in assembly.items():
            archive.write(source, f"asm/{name}.S")
            archive.write(build / f"{name}.elf", f"elf/{name}.elf")
        for name in mutations:
            archive.write(build / name / "simulate.txt", f"negative/{name}.log")
    suite = [row for row in rows if row["program"] in upstream]
    total_cycles = sum(row["cycles"] for row in suite)
    total_retired = sum(row["retired"] for row in suite)
    summary = dict(result="PASS", programs=len(rows), upstream_programs=len(suite),
                   all_retired=sum(row["retired"] for row in rows), seeds=generated, blocks_per_seed=BLOCKS,
                   cycles=total_cycles, retired=total_retired, cpi=total_cycles / total_retired if suite else None,
                   stalls=sum(row["stalls"] for row in suite),
                   redirects=sum(row["redirects"] for row in suite), directed=rows[0],
                   spike_commit=revision, monitor=counts, hazard_bins=cover, negative_checks=mutations,
                   rtl_sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes()) for p in sources},
                   elf_sha256={name: sha((build / f"{name}.elf").read_bytes()) for name in names},
                   traces_sha256=sha((results / "trazas.zip").read_bytes()))
    (results / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"PIPELINE_DIFFERENTIAL_PASS programs={len(rows)} retired={summary['all_retired']} "
          f"bins={len(cover)} mutations={len(mutations)}")


if __name__ == "__main__":
    main()

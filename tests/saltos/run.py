"""Compare early control transfers against the same Spike retirement traces."""
import argparse
import csv
import json
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / "caracterizacion"))
from rendimiento import REFERENCE, PIPE, REPO, pipeline, prepare, compare, rtl_trace, sha, write_csv


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--toolchain", type=Path, default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    parser.add_argument("--async-memory", action="store_true")
    parser.add_argument("--branch-fast", type=int, choices=(0,1,2), default=0)
    parser.add_argument("--fast-imem", action="store_true")
    parser.add_argument("--fast-dmem", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    destination = args.output or ROOT / "Resultados" / ("asincrona" if args.async_memory else "bram")
    destination.mkdir(parents=True, exist_ok=True)
    source = json.loads((REFERENCE / "resumen.json").read_text())
    if sha((REFERENCE / "trazas.zip").read_bytes()) != source["traces_sha256"]:
        raise RuntimeError("Spike reference hash mismatch")
    build = PIPE / "build/caracterizacion"
    build.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="saltos_", dir=build) as temporary:
        work = Path(temporary)
        names, references = prepare(work, args.toolchain, source)
        rows, micro = [], []
        memories = sorted((PIPE / "memoria").glob("*.mem"))
        configs = {}
        for enabled in (False, True):
            sim = work / "build" / ("early" if enabled else "baseline")
            sim.mkdir()
            (sim / "tests.txt").write_text(f"{len(names)}\n" + "\n".join(names) + "\n")
            defines = (() if args.async_memory else ("OPT_SYNC_MEMORY",)) + (("OPT_EARLY_BRANCH",) if enabled else ())
            if args.branch_fast:
                defines += (("OPT_BRANCH_SHARED" if args.branch_fast == 1 else "OPT_BRANCH_DIRECT"),)
            if args.fast_imem:
                defines += ("OPT_FAST_IMEM",)
            if args.fast_dmem:
                defines += ("OPT_FAST_DMEM",)
            print("XSim", sim.name, flush=True)
            log = pipeline.simulate("tb_pipeline", pipeline.active_sources(), PIPE / "tb_pipeline.sv", sim, memories, defines=defines, plusargs=("retire_cycles",))
            if f"PIPE_SUITE_PASS programs={len(names)}" not in log:
                raise RuntimeError("Incomplete suite")
            counts = {n: tuple(map(int, values)) for n, *values in re.findall(r"PIPE_PASS (\S+) cycles=(\d+) retired=(\d+) stalls=(\d+) redirects=(\d+)", log)}
            early = {n: int(v) for n, v in re.findall(r"EARLY_PASS (\S+) early=(\d+)", log)}
            for name in names:
                count = compare(rtl_trace(sim / f"{name}.csv"), references[name])
                cycles, retired, stalls, late = counts[name]
                if retired != count or cycles != retired + 4 + stalls + 2*late + early[name]:
                    raise RuntimeError(f"Incorrect cycle accounting: {name}")
            configs[enabled] = (sim, counts, early)
        base, opt = configs[False], configs[True]
        for name in names:
            b, o = base[1][name], opt[1][name]
            if b[1] != o[1]:
                raise RuntimeError(f"Different retirements: {name}")
            rows.append(dict(programa=name, retiros=b[1], ciclos_base=b[0], ciclos_anticipado=o[0], ahorro=b[0]-o[0], cargas_base=b[2], cargas_anticipado=o[2], saltos_tardios=o[3], saltos_tempranos=opt[2][name]))
            if name.startswith("micro_"):
                symbols = pipeline.run([args.toolchain / "riscv64-unknown-elf-nm.exe", "--defined-only", work / "build" / f"{name}.elf"], work, work / f"{name}_nm.txt")
                marks = {label: int(addr,16) for addr,label in re.findall(r"^([0-9a-f]+) \w measure_(begin|end)$", symbols,re.M)}
                pcs = [event["pc"] for event in references[name]]
                if set(marks) != {"begin", "end"} or any(pcs.count(pc) != 1 for pc in marks.values()):
                    raise RuntimeError(f"Measurement markers not unique: {name}")
                first,last = pcs.index(marks["begin"]),pcs.index(marks["end"])
                intervals=[]
                for sim, _, _ in (base,opt):
                    with (sim / f"{name}_cycles.csv").open() as stream:
                        timing = list(csv.DictReader(stream))
                    cycles = [int(row["cycle"]) for row in timing]
                    if len(cycles) != b[1] or any(a >= b for a, b in zip(cycles, cycles[1:])):
                        raise RuntimeError(f"Invalid timing trace: {name}")
                    intervals.append(cycles[last]-cycles[first])
                micro.append(dict(programa=name,retiros=last-first,ciclos_base=intervals[0],ciclos_anticipado=intervals[1],cpi_base=round(intervals[0]/(last-first),6),cpi_anticipado=round(intervals[1]/(last-first),6)))
        write_csv(destination / "programas.csv", rows)
        write_csv(destination / "microbenchmarks.csv", micro)
        with zipfile.ZipFile(destination / "evidencias.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for sim, _, _ in (base,opt):
                for path in sim.iterdir():
                    if path.is_file() and path.suffix in (".csv",".txt"):
                        archive.write(path, f"{sim.name}/{path.name}")
        summary = dict(branch_fast=args.branch_fast, fast_imem=args.fast_imem, fast_dmem=args.fast_dmem, resultado="PASS", sync_memory=not args.async_memory,
                       programas=len(rows), retiros=sum(r["retiros"] for r in rows),
                       ciclos_base=sum(r["ciclos_base"] for r in rows),
                       ciclos_anticipado=sum(r["ciclos_anticipado"] for r in rows),
                       elf_sha256=source["elf_sha256"], spike_sha256=source["traces_sha256"],
                       fuentes_sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes())
                                       for p in pipeline.active_sources() + [PIPE / "tb_pipeline.sv"]},
                       evidencia_sha256=sha((destination / "evidencias.zip").read_bytes()))
        (destination / "resumen.json").write_text(json.dumps(summary, indent=2)+"\n", encoding="utf-8")
        print(f"PASS {len(rows)} programs, {sum(r['ahorro'] for r in rows)} saved cycles", flush=True)


if __name__ == "__main__":
    main()

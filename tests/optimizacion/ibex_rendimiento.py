"""Repeat the 66-program Ibex comparison with its actual FPGA register file."""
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
from rendimiento import PIPE, REFERENCE, pipeline, prepare, sha, write_csv, rtl_trace, spike_trace, compare


def finalize(destination, source):
    campaign = pipeline.ibex_campaign
    with (zipfile.ZipFile(destination / "ibex_rendimiento.zip") as evidence,
          zipfile.ZipFile(REFERENCE / "trazas.zip") as reference,
          TemporaryDirectory(prefix="verify_ibex_", dir=PIPE / "build") as folder):
        comparisons = []
        for name in source["elf_sha256"]:
            golden = spike_trace(reference.read(f"spike/{name}.log").decode())
            for core in ("ibex2", "ibex3"):
                path = Path(folder) / "trace.csv"
                path.write_bytes(evidence.read(f"ibex/{name}/{core}.csv"))
                count = compare(rtl_trace(path), golden)
                comparisons.append(dict(programa=name, core=core, retiros=count, resultado="PASS"))
    with (destination / "ibex_programas.csv").open(newline="", encoding="utf-8") as stream:
        stored = list(csv.DictReader(stream))
    if [{key: str(value) for key, value in row.items()} for row in comparisons] != stored:
        raise RuntimeError("Archived comparison results differ")
    summary = dict(resultado="PASS", programas=len(source["elf_sha256"]), comparaciones=len(comparisons),
                   retiros_por_core=sum(row["retiros"] for row in comparisons if row["core"] == "ibex2"),
                   regfile="FPGA", source_revisions={name: rev for name, (rev, _) in campaign.UPSTREAM.items()},
                   testbench_sha256=sha((campaign.ROOT / "tb_ibex.sv").read_bytes()),
                   simulator_sha256=sha((campaign.ROOT / "simulate.sh").read_bytes()),
                   elf_sha256=source["elf_sha256"], evidencia_sha256=sha((destination / "ibex_rendimiento.zip").read_bytes()))
    (destination / "ibex_rendimiento.json").write_text(json.dumps(summary, indent=2)+"\n", encoding="utf-8")
    print(f"Verified {len(comparisons)} Ibex FPGA traces against Spike", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    parser.add_argument("--verify-archive", action="store_true")
    args = parser.parse_args()
    source = json.loads((REFERENCE / "resumen.json").read_text())
    reference_ibex = json.loads((REFERENCE / "resumen_ibex.json").read_text())
    if sha((REFERENCE / "trazas.zip").read_bytes()) != source["traces_sha256"]:
        raise RuntimeError("Changed reference archive")
    destination = ROOT / "Resultados"
    if args.verify_archive:
        finalize(destination, source)
        return
    with TemporaryDirectory(prefix="ibex_fpga_sim_", dir=PIPE / "build") as folder:
        work = Path(folder)
        names, references = prepare(work, args.toolchain, source)
        build = work / "build"
        (build / "fpga_register_file").touch()
        reference = PIPE / "build/ibex-ref"
        campaign = pipeline.ibex_campaign
        campaign.simulate_ibex(build, reference / "src", reference, reference_ibex["eda_image"], names, pipeline.run)
        rows, micro = [], []
        for name in names:
            for core in ("ibex2", "ibex3"):
                trace = rtl_trace(build / "ibex" / name / f"{core}.csv")
                count = compare(trace, references[name])
                rows.append(dict(programa=name, core=core, retiros=count, resultado="PASS"))
                if name not in campaign.BENCHMARKS:
                    continue
                symbols = pipeline.run([args.toolchain / "riscv64-unknown-elf-nm.exe", "--defined-only",
                                        build / f"{name}.elf"], build, build / f"{name}_nm.txt")
                markers = dict((label, int(address, 16)) for address, label in re.findall(
                    r"^([0-9a-f]+) \w measure_(begin|end)$", symbols, re.M))
                pcs = [event["pc"] for event in trace]
                first, last = pcs.index(markers["begin"]), pcs.index(markers["end"])
                with (build / "ibex" / name / f"{core}_cycles.csv").open(newline="", encoding="ascii") as stream:
                    cycles = list(csv.DictReader(stream))
                if len(cycles) != count:
                    raise RuntimeError(f"Cycle trace mismatch: {name}/{core}")
                elapsed = int(cycles[last]["cycle"]) - int(cycles[first]["cycle"])
                micro.append(dict(programa=name, core=core, retiros=last-first, ciclos=elapsed,
                                  cpi=round(elapsed/(last-first), 6)))
            print(f"Ibex FPGA PASS {name}", flush=True)
        write_csv(destination / "ibex_programas.csv", rows)
        write_csv(destination / "ibex_microbenchmarks.csv", micro)
        with zipfile.ZipFile(destination / "ibex_rendimiento.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for path in (build / "ibex").rglob("*"):
                if path.is_file() and path.suffix in (".csv", ".log", ".txt"):
                    archive.write(path, path.relative_to(build))
            archive.write(build / "ibex_build_and_run.log", "ibex_build_and_run.log")
            for name in campaign.BENCHMARKS:
                archive.write(build / f"{name}_nm.txt", f"symbols/{name}.txt")
    finalize(destination, source)


if __name__ == "__main__":
    main()

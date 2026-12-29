"""Measure execution with the same reduced memory size used for implementation."""
import argparse
import csv
import json
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory
import zipfile

from rendimiento import ROOT, REPO, PIPE, pipeline, sha, write_csv


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bits", type=int, choices=(8, 9, 10, 11, 12), required=True)
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    args = parser.parse_args()
    size = 1 << args.bits
    names = list(pipeline.ibex_campaign.BENCHMARKS)
    build = PIPE / "build/caracterizacion"
    build.mkdir(parents=True, exist_ok=True)
    destination = ROOT / "Resultados"
    rows, hashes = [], {}
    with TemporaryDirectory(prefix="compacto_", dir=build) as temporary:
        work = Path(temporary)
        sim = work / "xsim"
        sim.mkdir()
        (sim / "tests.txt").write_text(f"{len(names)}\n" + "\n".join(names) + "\n", encoding="ascii")
        addresses = {}
        for name, number in pipeline.ibex_campaign.BENCHMARKS.items():
            elf = work / f"{name}.elf"
            pipeline.run([args.toolchain / "riscv64-unknown-elf-gcc.exe", "-march=rv32i", "-mabi=ilp32",
                          "-mno-relax", "-nostdlib", "-static", f"-DBENCH_ID={number}",
                          "-T", ROOT / "compacto.ld", f"-Wl,--defsym=MEM_BYTES={size},--no-relax,--build-id=none",
                          ROOT / "compacto.S", "-o", elf], work, work / f"{name}_gcc.txt")
            hashes[name] = sha(elf.read_bytes())
            binary = work / f"{name}.bin"
            pipeline.run([args.toolchain / "riscv64-unknown-elf-objcopy.exe", "-O", "binary", elf, binary],
                         work, work / f"{name}_objcopy.txt")
            data = binary.read_bytes()
            if len(data) > size - 4:
                raise RuntimeError(f"Image exceeds memory: {name}")
            words = struct.unpack(f"<{size//4}I", data.ljust(size, b"\0"))
            (work / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")
            symbols = pipeline.run([args.toolchain / "riscv64-unknown-elf-nm.exe", "--defined-only", elf],
                                   work, work / f"{name}_nm.txt")
            addresses[name] = dict((label, int(address, 16)) for address, label in re.findall(
                r"^([0-9a-f]+) \w measure_(begin|end)$", symbols, re.M))
        sources = sorted((REPO / "core/monociclo").glob("*.v")) + sorted((REPO / "core/pipeline").glob("*.v"))
        log = pipeline.simulate("tb_compacto", sources, ROOT / "tb_compacto.sv", sim,
                                sorted((PIPE / "memoria").glob("*.mem")), defines=(f"MEM_BITS_{args.bits}",))
        if f"COMPACT_SUITE_PASS programs=7 bits={args.bits}" not in log:
            raise RuntimeError("Compact simulation did not finish")
        for name in names:
            traces = {}
            for core in ("mono", "pipe"):
                with (sim / f"{name}_{core}.csv").open(newline="", encoding="ascii") as stream:
                    trace = list(csv.DictReader(stream))
                if any(re.search(r"[xz]", value, re.I) for event in trace for value in event.values()):
                    raise RuntimeError(f"Unknown retired value: {name}/{core}")
                cycles = [int(event.pop("cycle")) for event in trace]
                if any(a >= b for a, b in zip(cycles, cycles[1:])):
                    raise RuntimeError(f"Nonmonotonic cycle count: {name}/{core}")
                traces[core] = trace, cycles
            mono, mc = traces["mono"]
            pipe_trace, pc = traces["pipe"]
            if mono != pipe_trace or len(mc) != mc[-1]:
                raise RuntimeError(f"Architectural mismatch: {name}")
            markers = addresses[name]
            pcs = [int(event["pc"], 16) for event in mono]
            if set(markers) != {"begin", "end"} or any(pcs.count(address) != 1 for address in markers.values()):
                raise RuntimeError(f"Invalid measurement markers: {name}")
            start, end = pcs.index(markers["begin"]), pcs.index(markers["end"])
            count = end - start
            mcycles, pcycles = mc[end] - mc[start], pc[end] - pc[start]
            expected_retired = 8 * (2 if name in ("micro_load_independent", "micro_load_use") else 3 if name == "micro_jalr_raw" else 1)
            expected_cycles = expected_retired + (8 if name == "micro_load_use" else 16 if name in ("micro_branch_taken", "micro_jalr_raw") else 0)
            if (count, mcycles, pcycles) != (expected_retired, expected_retired, expected_cycles):
                raise RuntimeError(f"Incorrect measured interval: {name}")
            rows.append(dict(programa=name, bits=args.bits, retiros=count, ciclos_monociclo=mcycles,
                             ciclos_pipeline=pcycles, cpi_monociclo=1, cpi_pipeline=round(pcycles/count, 6),
                             retiros_totales=len(mono), resultado="PASS"))
        archive_path = destination / f"compacto_{args.bits}.zip"
        with zipfile.ZipFile(archive_path, "w", zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(work.iterdir()):
                if path.is_file() and path.suffix in (".elf", ".txt"):
                    archive.write(path, path.name)
            for path in sorted(sim.iterdir()):
                if path.is_file() and path.suffix in (".csv", ".txt"):
                    archive.write(path, f"xsim/{path.name}")
    write_csv(destination / f"compacto_{args.bits}.csv", rows)
    sources += [ROOT / name for name in ("compacto.S", "compacto.ld", "tb_compacto.sv", "compacto.py")]
    manifest = dict(resultado="PASS", bits=args.bits, programas=len(rows), elf_sha256=hashes,
                    sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes()) for p in sources},
                    evidencia_sha256=sha(archive_path.read_bytes()))
    (destination / f"compacto_{args.bits}.json").write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")
    print(f"PASS: 7 compact programs, {size} bytes per memory", flush=True)


if __name__ == "__main__":
    main()

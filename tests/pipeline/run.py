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
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
BUILD = ROOT / "build"
RESULTS = ROOT / "Resultados"
MONO = ROOT.parent / "riscv"
SPIKE = ROOT.parent / "spike"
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
    if result.returncode or re.search(r"^\s*(?:ERROR:|Fatal:)", text, re.M):
        raise RuntimeError(f"{log}\n{text[-4000:]}")
    return text


def simulate(top, sources, bench, work, memories):
    work.mkdir(parents=True, exist_ok=True)
    tools = {name: shutil.which(name) for name in ("xvlog", "xelab", "xsim")}
    if not all(tools.values()):
        raise RuntimeError("Add the Vivado bin directory to PATH")
    for path in memories:
        shutil.copyfile(path, work / path.name)
    run([tools["xvlog"], *sources], work, work / "compile.txt")
    run([tools["xvlog"], "-sv", bench], work, work / "compile_bench.txt")
    run([tools["xelab"], top, "-s", top, "-debug", "typical"], work, work / "elaborate.txt")
    return run([tools["xsim"], top, "-runall"], work, work / "simulate.txt")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", action="store_true", help="Reproduce the original pipeline failure")
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    args = parser.parse_args()
    RESULTS.mkdir(exist_ok=True)
    if args.baseline:
        legacy = REPO / "docs/historico/pipeline"
        text = simulate("tb_baseline", sorted(legacy.glob("*.v")), ROOT / "tb_baseline.v",
                        BUILD / "baseline", sorted((ROOT / "memoria").glob("*.mem")))
        if "BASELINE_FAILURE_REPRODUCED" not in text:
            raise RuntimeError("The baseline bench did not reproduce the failure")
        print(next(line for line in text.splitlines() if line.startswith("BASELINE x2=")))
        return

    (RESULTS / "resumen.json").write_text('{"result":"RUNNING"}\n')
    BUILD.mkdir(exist_ok=True)
    work = BUILD / "xsim"
    work.mkdir(exist_ok=True)
    manifest = json.loads((MONO / "Resultados/resumen.json").read_text(encoding="utf-8"))
    names = ["hazards", *manifest["tests"]]
    (work / "tests.txt").write_text(f"{len(names)}\n" + "\n".join(names) + "\n", encoding="ascii")
    gcc = args.toolchain / "riscv64-unknown-elf-gcc.exe"
    objcopy = args.toolchain / "riscv64-unknown-elf-objcopy.exe"
    with zipfile.ZipFile(MONO / "artefactos_rv32i.zip") as archive:
        for name in manifest["tests"]:
            elf = archive.read(f"build/{name}.elf")
            if sha(elf) != manifest["elf_sha256"][name]:
                raise RuntimeError(f"Archived ELF differs from the monocycle manifest: {name}")
            (BUILD / f"{name}.elf").write_bytes(elf)
    run([gcc, "-march=rv32i", "-mabi=ilp32", "-mno-relax", "-nostdlib", "-static",
         "-I", MONO / "env", "-T", MONO / "env/link.ld", "-Wl,--no-relax,--build-id=none",
         ROOT / "hazards.S", "-o", BUILD / "hazards.elf"], BUILD, BUILD / "hazards_compile.txt")
    for name in names:
        binary = BUILD / f"{name}.bin"
        run([objcopy, "-O", "binary", BUILD / f"{name}.elf", binary], BUILD, BUILD / "objcopy.txt")
        image = binary.read_bytes()
        if not image or len(image) >= 0xf000:
            raise RuntimeError(f"Image exceeds the program map: {name}")
        words = struct.unpack("<16384I", image.ljust(65536, b"\0"))
        (BUILD / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")

    common = ["Instruction_memory", "My_memory", "Data_memory", "regfile", "ImmExt",
              "Main_decoder", "ALU_decoder", "alu_top", "zero_extend_comp", "shifter_top",
              "mux2_1", "mux8_1_32", "and32", "or32", "xor32"]
    sources = [REPO / f"core/monociclo/{name}.v" for name in common]
    sources += sorted((REPO / "core/pipeline").glob("*.v"))
    memories = sorted((REPO / "docs/historico/monociclo/Simu").glob("*.mem"))
    print("XSim: pipeline ISA suite and directed hazards", flush=True)
    text = simulate("tb_pipeline", sources, ROOT / "tb_pipeline.sv", work, memories)
    if f"PIPE_SUITE_PASS programs={len(names)}" not in text or "PIPE_IO_PASS" not in text:
        raise RuntimeError("Pipeline simulation did not report all terminal markers")
    (RESULTS / "xsim.log").write_text(text, encoding="utf-8")
    metrics = {name: tuple(map(int, (cycles, retired, stalls, redirects)))
               for name, cycles, retired, stalls, redirects in re.findall(
                   r"^PIPE_PASS (\w+) cycles=(\d+) retired=(\d+) stalls=(\d+) redirects=(\d+)", text, re.M)}
    if set(metrics) != set(names):
        raise RuntimeError("Missing pipeline measurements")

    docker = ["docker", "run", "--rm", "--network=none"]
    revision = subprocess.check_output([*docker, "--entrypoint", "git", IMAGE,
                                        "-C", "/src", "rev-parse", "HEAD"], text=True, timeout=60).strip()
    if revision != PIN:
        raise RuntimeError(f"Unexpected Spike revision: {revision}")
    subprocess.run([*docker, "--entrypoint", "git", IMAGE, "-C", "/src", "diff", "--exit-code"],
                   check=True, timeout=60)
    mount = f"type=bind,source={BUILD},target=/programs,readonly"
    rows = []
    for name in names:
        rtl = rtl_trace(work / f"{name}.csv")
        cycles, retired, stalls, redirects = metrics[name]
        if len(rtl) != retired:
            raise RuntimeError(f"Trace/retirement count mismatch: {name}")
        log = BUILD / f"spike_{name}.log"
        reference = run([*docker, "--mount", mount, IMAGE, "--isa=RV32I_zicclsm", "--priv=m",
                         "-m0:65536", "--pc=0", "--disable-dtb", "--no-dm", "--log-commits",
                         f"--instructions={retired + 1}", f"/programs/{name}.elf"], BUILD, log)
        try:
            compare(rtl, spike_trace(reference))
        except ValueError as error:
            raise RuntimeError(f"First difference in {name}: {error}") from error
        rows.append(dict(program=name, cycles=cycles, retired=retired, stalls=stalls,
                         redirects=redirects, cpi=round(cycles / retired, 6), result="PASS"))
        print(f"DIFF_PASS {name} cycles={cycles} retired={retired} CPI={cycles / retired:.3f}", flush=True)

    with (RESULTS / "resultados.csv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    with zipfile.ZipFile(RESULTS / "trazas.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name in names:
            archive.write(work / f"{name}.csv", f"rtl/{name}.csv")
            archive.write(BUILD / f"spike_{name}.log", f"spike/{name}.log")
        archive.write(BUILD / "hazards.elf", "elf/hazards.elf")
    suite = rows[1:]
    total_cycles = sum(row["cycles"] for row in suite)
    total_retired = sum(row["retired"] for row in suite)
    summary = dict(result="PASS", programs=len(rows), upstream_programs=len(suite),
                   cycles=total_cycles, retired=total_retired, cpi=total_cycles / total_retired,
                   stalls=sum(row["stalls"] for row in suite),
                   redirects=sum(row["redirects"] for row in suite), directed=rows[0],
                   spike_commit=revision, rtl_sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes()) for p in sources},
                   elf_sha256={name: sha((BUILD / f"{name}.elf").read_bytes()) for name in names},
                   traces_sha256=sha((RESULTS / "trazas.zip").read_bytes()))
    (RESULTS / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"PIPELINE_DIFFERENTIAL_PASS programs={len(rows)} upstream_CPI={summary['cpi']:.3f}")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        RESULTS.mkdir(exist_ok=True)
        (RESULTS / "resumen.json").write_text(json.dumps({"result": "FAIL", "reason": str(error)}, indent=2))
        raise

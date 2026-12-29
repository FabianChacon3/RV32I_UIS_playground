"""Compile upstream rv32ui sources and run both corrected RTL tops using XSim."""
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess

ROOT = Path(__file__).resolve().parent
REPO = ROOT / "vendor/riscv-tests"
BUILD = ROOT / "build"
RUN = ROOT / "Resultados"
RTL = ROOT.parents[1] / "core/monociclo"
PIN = "61d7d4863db26c864aeeb84c8381b614b762085e"


def command(args, logfile, cwd=None, timeout=180):
    with logfile.open("w", encoding="utf-8") as stream:
        stream.write(subprocess.list2cmdline([str(a) for a in args]) + "\n")
        stream.flush()
        result = subprocess.run([str(a) for a in args], cwd=cwd or RUN, stdout=stream,
                                stderr=subprocess.STDOUT, timeout=timeout)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {logfile}\n"
                           + logfile.read_text(encoding="utf-8", errors="replace")[-4000:])


def git(*args):
    return subprocess.check_output(
        ["git", "-c", f"safe.directory={REPO.as_posix()}", "-C", str(REPO), *args],
        text=True).strip()


def main():
    global BUILD, RUN
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--trace", action="store_true", help="Export architectural traces for Spike comparison")
    parser.add_argument("--output", type=Path, help="Use separate build/ and Resultados/ directories under this path")
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    args = parser.parse_args()
    if args.output:
        BUILD = args.output.resolve() / "build"
        RUN = args.output.resolve() / "Resultados"
    BUILD.mkdir(parents=True, exist_ok=True)
    RUN.mkdir(parents=True, exist_ok=True)
    if not REPO.is_dir():
        raise RuntimeError("Missing vendor/riscv-tests; clone the pinned upstream repository first.")
    commit = git("rev-parse", "HEAD")
    if commit != PIN:
        raise RuntimeError(f"Expected upstream {PIN}, found {commit}.")
    git("diff", "--exit-code", "--", "isa")
    gcc = args.toolchain / "riscv64-unknown-elf-gcc.exe"
    objcopy = args.toolchain / "riscv64-unknown-elf-objcopy.exe"
    objdump = args.toolchain / "riscv64-unknown-elf-objdump.exe"
    for binary in [gcc, objcopy, objdump]:
        if not binary.is_file():
            raise RuntimeError(f"Missing {binary}; use --toolchain <bin-directory>.")
    xsim_tools = {name: shutil.which(name) for name in ("xvlog", "xelab", "xsim")}
    if not all(xsim_tools.values()):
        raise RuntimeError("Add the Vivado bin directory to PATH.")
    # Select exactly the upstream Makefrag list, excluding the separate Zifencei extension.
    fragment = (REPO / "isa/rv32ui/Makefrag").read_text()
    listed = fragment.split("rv32ui_sc_tests =", 1)[1].split("rv32ui_p_tests", 1)[0]
    names = re.findall(r"\b[a-z][a-z0-9_]*\b", listed)
    available = {p.stem for p in (REPO / "isa/rv32ui").glob("*.S")}
    assert set(names) == available, "Makefrag/source mismatch"
    names.remove("fence_i")
    assert len(names) == 42 and len(set(names)) == 42
    flags = ["-march=rv32i", "-mabi=ilp32", "-mcmodel=medany", "-mno-relax",
             "-nostdlib", "-nostartfiles", "-static", "-I", ROOT / "env",
             "-I", REPO / "isa/macros/scalar", "-T", ROOT / "env/link.ld",
             "-Wl,--no-relax", "-Wl,--build-id=none"]
    compiler = subprocess.check_output([str(gcc), "--version"], text=True).splitlines()[0]
    print(compiler, flush=True)
    for index, name in enumerate(names, 1):
        elf = BUILD / f"{name}.elf"
        command([gcc, *flags, REPO / f"isa/rv32ui/{name}.S", "-o", elf,
                 f"-Wl,-Map,{(BUILD / (name + '.map')).as_posix()}"], BUILD / f"{name}_compile.log")
        header = elf.read_bytes()[:52]
        assert header[:6] == b"\x7fELF\x01\x01" and struct.unpack_from("<H", header, 18)[0] == 243
        assert struct.unpack_from("<I", header, 24)[0] == 0, "ELF entry must be zero"
        command([objcopy, "-O", "binary", elf, BUILD / f"{name}.bin"], BUILD / f"{name}_objcopy.log")
        command([objdump, "-d", "-M", "no-aliases", elf], BUILD / f"{name}.disasm")
        image = (BUILD / f"{name}.bin").read_bytes()
        if len(image) >= 0xf000:
            raise RuntimeError(f"Image exceeds memory map: {name}")
        image = image.ljust(65536, b"\0")
        words = struct.unpack("<16384I", image)
        (BUILD / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word in words), encoding="ascii")
        print(f"COMPILED {index}/{len(names)} {name}", flush=True)
    (RUN / "tests.txt").write_text(str(len(names)) + "\n" + "\n".join(names) + "\n", encoding="ascii")
    for memory in (ROOT.parents[1] / "docs/historico/monociclo/Simu").glob("*.mem"):
        shutil.copyfile(memory, RUN / memory.name)
    sources = sorted(RTL.glob("*.v"))
    command([xsim_tools["xvlog"], *sources, "-log", "compile.log"], RUN / "compile_console.log")
    command([xsim_tools["xvlog"], "-sv", ROOT / "tb_regresion.sv", ROOT / "tb_carga.sv", ROOT / "tb_riscv_tests.sv",
             "-log", "compile_tests.log"], RUN / "compile_tests_console.log")
    logs = {}
    for top, runtime in [("tb_regresion", "10 us"), ("tb_carga", "10 us"), ("tb_riscv_tests", "9 ms")]:
        print(f"ELABORATING {top}", flush=True)
        command([xsim_tools["xelab"], top, "-s", top, "-debug", "typical", "-log", f"{top}_elaborate.log"],
                RUN / f"{top}_elaborate_console.log", timeout=300)
        waves = ([f"log_wave /{top}/*"] if top != "tb_riscv_tests" else
                 [f"log_wave /{top}/core/{signal}" for signal in ("PC", "instr", "ALUResult", "WD3_reg", "RegWrite", "MemWrite")])
        script = RUN / f"{top}.tcl"
        script.write_text("\n".join([*waves, f"run {runtime}", "quit"]) + "\n", encoding="ascii")
        print(f"SIMULATING {top}", flush=True)
        extra = ["-testplusarg", "TRACE"] if args.trace and top == "tb_riscv_tests" else []
        command([xsim_tools["xsim"], top, "-tclbatch", script.name, "-log", f"{top}_simulate.log", *extra],
                RUN / f"{top}_simulate_console.log", timeout=300)
        text = (RUN / f"{top}_simulate.log").read_text(encoding="utf-8", errors="replace")
        logs[top] = text
        if re.search(r"Fatal:|ERROR:|TEST_FAIL|LOAD_FAIL|TEST_TIMEOUT|LOAD_TIMEOUT|SUITE_TIMEOUT|AUDIT_TIMEOUT", text):
            raise RuntimeError(f"Functional failure in {top}:\n" + text[-5000:])
        if top == "tb_regresion":
            if "AUDIT_SUMMARY checks=418 passed=418 failed=0" not in text or "TEST_PASS" not in text:
                raise RuntimeError("Directed regression did not complete all 418 checks.")
        elif top == "tb_carga":
            if "LOAD_PASS checks=27" not in text:
                raise RuntimeError("Loading/reset/address-map checks incomplete.")
        elif "SUITE_PASS tests=42 executions=84" not in text:
            raise RuntimeError("Upstream regression incomplete.")
        print(f"PASS {top}", flush=True)
    results = re.findall(r"TEST_PASS rv32ui-(\w+) core=PASS loader=PASS cycles=(\d+)", logs["tb_riscv_tests"])
    assert len(results) == len(names) and {n for n, _ in results} == set(names)
    with (RUN / "resultados.csv").open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["test", "RV32I", "RV32_loader", "cycles"])
        writer.writerows((name, "PASS", "PASS", cycles) for name, cycles in results)
    manifest = {
        "upstream": "https://github.com/riscv-software-src/riscv-tests",
        "commit": commit, "compiler": compiler, "flags": [str(f) for f in flags],
        "target": "RV32I", "environment": "custom bare-metal TVM, tohost=0xf000",
        "tests": names, "passed_tests": len(results), "passed_executions": len(results)*2,
        "excluded": {"fence_i": "Zifencei extension, outside -march=rv32i; self-modifying code requires coherent I/D memory"},
        "directed_checks": 418,
        "loading_reset_map_checks": 27,
        "testbench_sha256": {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in ROOT.glob("tb_*.sv")},
        "trace_sha256": {f"{top}_{name}.csv": hashlib.sha256((RUN / f"{top}_{name}.csv").read_bytes()).hexdigest()
                         for top in ("core", "loader") for name in names if args.trace},
        "rtl_sha256": {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sources},
        "environment_sha256": {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in (ROOT / "env").iterdir()},
        "elf_sha256": {n: hashlib.sha256((BUILD / f"{n}.elf").read_bytes()).hexdigest() for n in names},
    }
    (RUN / "resumen.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("ALL_PASS: 418 directed checks; 42 upstream tests on 2 tops (84 executions).", flush=True)


if __name__ == "__main__":
    main()

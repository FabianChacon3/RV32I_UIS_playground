"""Smoke-test and implement the three-stage Ibex comparison system."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / "caracterizacion"))
from rendimiento import pipeline, PIPE, sha


def finalize(destination, inputs, code=None):
    archive_path = destination / "informes.zip"
    expected = ["utilization_route.rpt", "route.rpt", "timing_route.rpt", "reg_to_reg.rpt", "drc.rpt"]
    with zipfile.ZipFile(archive_path) as archive:
        missing = [name for name in expected if name not in archive.namelist()]
        transcript = archive.read("transcript.txt").decode(errors="replace")
        smoke = archive.read("simulate.txt").decode(errors="replace")
        passed = not missing and "route_design completed successfully" in transcript and "IBEX_SYSTEM_PASS" in smoke
        if code is not None:
            passed = passed and code == 0
    result = "PASS" if passed else "FAIL"
    manifest = dict(result=result, returncode=code, missing_reports=missing, part="xc7a35tcpg236-1",
                    period_ns=15, bits=16, source_sha256={p.name: sha(p.read_bytes()) for p in inputs},
                    tcl_sha256=sha((ROOT / "ibex_sistema.tcl").read_bytes()),
                    archive_sha256=sha(archive_path.read_bytes()))
    (destination / "resumen.json").write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")
    print("Ibex system", result, flush=True)
    if result != "PASS":
        raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-archive", action="store_true")
    args = parser.parse_args()
    build = PIPE / "build/ibex_opt_sintesis"
    source = build / "ibex_fpga_native.v"
    regfile = build / "ibex_register_file_fpga.sv"
    system = ROOT / "ibex_system.v"
    bench = ROOT / "tb_ibex_system.sv"
    destination = ROOT / "Resultados/ibex3_sistema"
    destination.mkdir(exist_ok=True)
    inputs = [source, regfile, system, bench]
    if args.verify_archive:
        finalize(destination, inputs)
        return
    with TemporaryDirectory(prefix="ibex_system_", dir=build) as folder:
        work = Path(folder)
        pipeline.run([shutil.which("xvlog"), "-sv", *inputs], work, work / "compile.txt")
        pipeline.run([shutil.which("xelab"), "tb_ibex_system", "-s", "tb_ibex_system", "-debug", "typical",
                      "--timescale", "1ns/1ps", "--override_timeunit", "--override_timeprecision"],
                     work, work / "elaborate.txt")
        log = pipeline.run([shutil.which("xsim"), "tb_ibex_system", "-runall"], work, work / "simulate.txt")
        if "IBEX_SYSTEM_PASS" not in log:
            raise RuntimeError("The comparison system did not execute the loader smoke test")
        print("Ibex system smoke test PASS", flush=True)
        command = [shutil.which("vivado"), "-mode", "batch", "-nojournal", "-nolog", "-source",
                   str(ROOT / "ibex_sistema.tcl"), "-tclargs", str(source), str(regfile), str(system), str(work)]
        with (work / "transcript.txt").open("w", encoding="utf-8") as stream:
            code = subprocess.run(command, cwd=work, stdout=stream, stderr=subprocess.STDOUT, timeout=900).returncode
        with zipfile.ZipFile(destination / "informes.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for path in work.iterdir():
                if path.is_file() and path.suffix in (".txt", ".rpt", ".xdc", ".log"):
                    archive.write(path, path.name)
    finalize(destination, inputs, code)


if __name__ == "__main__":
    main()

"""Synthesize the pinned Ibex FPGA register-file configurations in Vivado."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
BUILD = REPO / "tests/pipeline/build/ibex_opt_sintesis"
REFERENCE = REPO / "tests/pipeline/build/pipeline_7641d2b4c91a"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    source = BUILD / "ibex_fpga_native.v"
    regfile = BUILD / "ibex_register_file_fpga.sv"
    if not source.is_file():
        raise RuntimeError("Run ibex_preparar.sh using the local EDA image before synthesis")
    results = ROOT / "Resultados"
    with zipfile.ZipFile(results / "ibex_fuentes.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        for name in ("ibex_fpga_native.v", "ibex_register_file_fpga.sv", "preparacion.log", "sources.txt"):
            archive.write(BUILD / name, name)
    for wb in (0, 1):
        destination = results / f"ibex{2+wb}_fpga"
        destination.mkdir(exist_ok=True)
        with TemporaryDirectory(prefix="ibex_synth_", dir=BUILD) as folder:
            work = Path(folder)
            command = [shutil.which("vivado"), "-mode", "batch", "-nojournal", "-nolog",
                       "-source", str(ROOT / "ibex_sintesis.tcl"), "-tclargs", str(source), str(regfile), str(wb), str(work)]
            with (work / "transcript.txt").open("w", encoding="utf-8") as stream:
                code = subprocess.run(command, cwd=work, stdout=stream, stderr=subprocess.STDOUT, timeout=600).returncode
            with zipfile.ZipFile(destination / "informes.zip", "w", zipfile.ZIP_DEFLATED) as archive:
                for path in work.iterdir():
                    if path.is_file() and path.suffix in (".txt", ".rpt", ".xdc"):
                        archive.write(path, path.name)
            expected = ("utilization_synth.rpt", "hierarchy_synth.rpt", "timing_synth.rpt")
            passed = code == 0 and all((work / name).is_file() for name in expected)
        info = dict(result="PASS" if passed else "FAIL", returncode=code, part="xc7a35tcpg236-1",
                    period_ns=15, writeback_stage=wb, register_file="FPGA", rv32m="None", branch_target_alu=True,
                    ibex_revision="38c070939183cc10940b66c8e9e04eeca6b65470",
                    source_sha256=sha(source), native_regfile_sha256=sha(regfile), wrapper_sha256=sha(ROOT / "ibex_fpga.sv"),
                    tcl_sha256=sha(ROOT / "ibex_sintesis.tcl"),
                    reference_archives={p.name: sha(p) for p in REFERENCE.glob("*_source.tar")},
                    archive_sha256=sha(destination / "informes.zip"))
        (destination / "resumen.json").write_text(json.dumps(info, indent=2)+"\n", encoding="utf-8")
        print(f"Ibex {2+wb} stages: {info['result']}", flush=True)
        if not passed:
            raise SystemExit(1)


if __name__ == "__main__":
    main()

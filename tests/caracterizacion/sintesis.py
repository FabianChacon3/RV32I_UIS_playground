"""Run Vivado on the current RTL and retain the reports for each configuration."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
TOPS = ("RV32I", "RV32I_Pipe_IRQ")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top", choices=TOPS, required=True)
    parser.add_argument("--mode", choices=("isolated", "integrated"), required=True)
    parser.add_argument("--bits", type=int, required=True)
    parser.add_argument("--timeout", type=int, default=900)
    parser.add_argument("--output", type=Path, help="Override the report destination")
    parser.add_argument("--sync-memory", action="store_true")
    parser.add_argument("--block-mono", action="store_true")
    parser.add_argument("--early-branch", action="store_true")
    parser.add_argument("--branch-fast", type=int, choices=(0,1,2), default=0)
    parser.add_argument("--fast-imem", action="store_true")
    parser.add_argument("--fast-dmem", action="store_true")
    parser.add_argument("--synth-only", action="store_true")
    args = parser.parse_args()
    if args.block_mono and (not args.sync_memory or args.top != "RV32I"):
        parser.error("--block-mono requires RV32I and --sync-memory")
    executable = shutil.which("vivado")
    if not executable:
        raise RuntimeError("Vivado is required on PATH")
    destination = args.output or ROOT / "Resultados" / f"{args.top}_{args.mode}_{args.bits}"
    destination.mkdir(parents=True, exist_ok=True)
    sources = sorted((REPO / "core").glob("*/*.v"))
    sources += [ROOT / "sintesis.tcl", ROOT / "sintesis.py",
                REPO / "tests/pipeline/memoria_irq/memorias_sintesis.v"]
    sources += sorted((REPO / "tests/pipeline/memoria").glob("*.mem"))
    manifest = {"top": args.top, "mode": args.mode, "bits": args.bits, "sync_memory": args.sync_memory,
                "early_branch": args.early_branch, "branch_fast": args.branch_fast,
                "fast_imem": args.fast_imem, "fast_dmem": args.fast_dmem, "synth_only": args.synth_only, "block_mono": args.block_mono,
                "part": "xc7a35tcpg236-1", "target_period_ns": 15,
                "sha256": {p.relative_to(REPO).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                           for p in sources}}
    build = REPO / "tests/pipeline/build/caracterizacion"
    build.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="sintesis_", dir=build, ignore_cleanup_errors=True) as temporary:
        work = Path(temporary)
        command = [executable, "-mode", "batch", "-nojournal", "-nolog", "-source",
                   str(ROOT / "sintesis.tcl"), "-tclargs", args.top, str(args.bits),
                   args.mode, str(work), str(int(args.sync_memory)), str(int(args.synth_only)), str(int(args.block_mono)), str(int(args.early_branch)), str(args.branch_fast), str(int(args.fast_imem)), str(int(args.fast_dmem))]
        print(f"Vivado {args.top} {args.mode} {args.bits}: {work}", flush=True)
        with (work / "transcript.txt").open("w", encoding="utf-8") as log:
            process = subprocess.Popen(command, cwd=work, stdout=log, stderr=subprocess.STDOUT)
            try:
                manifest["returncode"] = process.wait(timeout=args.timeout)
            except subprocess.TimeoutExpired:
                # Terminate Vivado and its synthesis helpers before archiving and
                # cleaning the temporary working directory on Windows.
                import psutil
                children = psutil.Process(process.pid).children(recursive=True)
                for child in reversed(children):
                    try:
                        child.kill()
                    except psutil.NoSuchProcess:
                        pass
                if process.poll() is None:
                    process.kill()
                process.wait()
                _, active = psutil.wait_procs(children, timeout=10)
                manifest["remaining_processes"] = [child.pid for child in active]
                manifest["returncode"] = "TIMEOUT"
        expected = ["utilization_synth.rpt", "hierarchy_synth.rpt", "timing_synth.rpt"]
        if args.mode == "integrated" and not args.synth_only:
            expected += ["route.rpt", "utilization_route.rpt", "hierarchy_route.rpt",
                         "timing_route.rpt", "critical_route.rpt", "reg_to_reg.rpt", "timing.csv", "drc.rpt"]
        manifest["missing_reports"] = [name for name in expected if not (work / name).is_file()]
        manifest["result"] = "PASS" if manifest["returncode"] == 0 and not manifest["missing_reports"] else "FAIL"
        with zipfile.ZipFile(destination / "informes.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(work.iterdir()):
                if path.is_file() and (path.suffix in (".rpt", ".txt", ".xdc", ".csv") or path.name == "constraints.xdc"):
                    archive.write(path, path.name)
        manifest["archive_sha256"] = hashlib.sha256((destination / "informes.zip").read_bytes()).hexdigest()
        (destination / "resumen.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"{manifest['result']} {destination}", flush=True)
    if manifest["result"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()

"""Repeat the existing exception, IRQ and hazard audits on the optimized RTL."""
import argparse
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / "caracterizacion"))
from rendimiento import pipeline, PIPE, REPO, sha


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--early-branch", action="store_true")
    parser.add_argument("--sync-memory", action="store_true")
    parser.add_argument("--toolchain", type=Path,
                        default=Path(r"C:\Xilinx\Vitis\2024.2\gnu\riscv\nt\riscv64-unknown-elf\bin"))
    parser.add_argument("--branch-fast", type=int, choices=(0,1,2), default=0)
    parser.add_argument("--fast-imem", action="store_true")
    parser.add_argument("--fast-dmem", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    destination = ROOT / "Resultados" / ("dirigidas_sync" if args.sync_memory else "dirigidas_async")
    if args.early_branch:
        destination = ROOT.parent / "saltos/Resultados" / ("dirigidas_sync" if args.sync_memory else "dirigidas_async")
    destination = args.output or destination
    destination.mkdir(parents=True, exist_ok=True)
    sources = pipeline.active_sources()

    def simulate(*positional, **kwargs):
        if args.sync_memory:
            kwargs["defines"] = kwargs.get("defines", ()) + ("OPT_SYNC_MEMORY",)
        if args.early_branch:
            kwargs["defines"] = kwargs.get("defines", ()) + ("OPT_EARLY_BRANCH",)
        if args.branch_fast:
            kwargs["defines"] = kwargs.get("defines", ()) + (("OPT_BRANCH_SHARED" if args.branch_fast == 1 else "OPT_BRANCH_DIRECT"),)
        if args.fast_imem:
            kwargs["defines"] += ("OPT_FAST_IMEM",)
        if args.fast_dmem:
            kwargs["defines"] += ("OPT_FAST_DMEM",)
        return pipeline.simulate(*positional, **kwargs)

    with TemporaryDirectory(prefix="opt_dirigidas_", dir=PIPE / "build") as folder:
        work = Path(folder)
        results = {}
        if not args.sync_memory and not args.early_branch:
            hazard = work / "hazards"
            hazard.mkdir()
            pipeline.audit(hazard)
            results["hazards"] = "PASS"
        for name, campaign in (("excepciones", pipeline.exception_campaign),
                               ("memoria_irq", pipeline.memory_irq_campaign)):
            target = work / name
            target.mkdir()
            failed = campaign.audit(target, args.toolchain, sources, pipeline.run, simulate,
                                    pipeline.spike_trace, pipeline.IMAGE, pipeline.PIN)
            results[name] = {"failed": failed, "result": "PASS" if not failed else "FAIL"}
            (destination / f"{name}.csv").write_bytes((target / "resultados.csv").read_bytes())
        with zipfile.ZipFile(destination / "evidencias.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for path in work.rglob("*"):
                if path.is_file() and path.suffix in (".csv", ".txt", ".log", ".wdb", ".elf") and "xsim.dir" not in path.parts:
                    archive.write(path, path.relative_to(work).as_posix())
    sources += [PIPE / "excepciones/tb_excepciones.sv", PIPE / "memoria_irq/tb_memoria_irq.sv",
                REPO / "docs/auditoria/pipeline/tb_auditoria.sv", Path(__file__)]
    info = dict(branch_fast=args.branch_fast, fast_imem=args.fast_imem, fast_dmem=args.fast_dmem, sync_memory=args.sync_memory, early_branch=args.early_branch, resultados=results,
                sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes()) for p in sources},
                evidencia_sha256=sha((destination / "evidencias.zip").read_bytes()))
    (destination / "resumen.json").write_text(json.dumps(info, indent=2)+"\n", encoding="utf-8")
    if any(result.get("failed") for result in results.values() if isinstance(result, dict)):
        raise SystemExit(1)


if __name__ == "__main__":
    main()

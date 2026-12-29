"""Run the original monocycle unit checks and the new BRAM cancellation test."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / "caracterizacion"))
from rendimiento import pipeline, REPO, PIPE, sha


def main():
    sources = sorted((REPO / "core/monociclo").glob("*.v"))
    memories = sorted((REPO / "docs/historico/monociclo/Simu").glob("*.mem"))
    tests = (
        (REPO / "tests/riscv/tb_regresion.sv", "TEST_PASS", ""),
        (REPO / "tests/riscv/tb_carga.sv", "LOAD_PASS checks=27", ""),
        (ROOT / "tb_mono_bram.sv", "BRAM_MONO_PASS", "clk reset loading core/PC core/loadWait core/loadPending core/RegFile/WE core/RESULT"),
    )
    destination = ROOT / "Resultados"
    with TemporaryDirectory(prefix="opt_units_", dir=PIPE / "build") as folder:
        work = Path(folder)
        results = {}
        for bench, marker, signals in tests:
            log = pipeline.simulate(bench.stem, sources, bench, work / bench.stem, memories,
                                    wave_signals=signals, wave_duration="10 us")
            if marker not in log:
                raise RuntimeError(f"No PASS in {bench.name}")
            results[bench.stem] = [line for line in log.splitlines() if marker in line]
            print(bench.stem, "PASS", flush=True)
        with zipfile.ZipFile(destination / "unitarias.zip", "w", zipfile.ZIP_DEFLATED) as archive:
            for path in work.rglob("*"):
                if path.is_file() and path.suffix in (".txt", ".wdb", ".tcl") and "xsim.dir" not in path.parts:
                    archive.write(path, path.relative_to(work).as_posix())
    sources += [bench for bench, _, _ in tests]
    (destination / "unitarias.json").write_text(json.dumps(
        dict(resultado="PASS", resultados=results, sha256={p.relative_to(REPO).as_posix(): sha(p.read_bytes()) for p in sources},
             evidencia_sha256=sha((destination / "unitarias.zip").read_bytes())), indent=2)+"\n", encoding="utf-8")


if __name__ == "__main__":
    main()

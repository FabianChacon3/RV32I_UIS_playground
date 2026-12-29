"""Archive the Vivado endpoint analysis without copying the routed checkpoint."""
import hashlib
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
WORK = REPO / "tests/pipeline/build/temporizacion_base"
RESULTS = ROOT / "Resultados"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    manifest_path = RESULTS / "base_repetido_fuentes.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for name, expected in manifest["fuentes_sha256"].items():
        if sha(REPO / name) != expected:
            raise RuntimeError(f"Source differs from analyzed configuration: {name}")
    manifest["fuentes_sha256"]["tests/temporizacion/complemento.tcl"] = sha(ROOT / "complemento.tcl")
    groups = ("imem_address", "imem_logic", "dmem_bram", "dmem_logic", "pc", "decode",
              "execute", "memory", "writeback", "csr", "regfile")
    required = ["endpoint_groups.csv", "timing.csv", "timing_route.rpt", "methodology.rpt",
                "clock_interaction.rpt", "qor_assessment.rpt", "hold.rpt", "fanout.rpt",
                "route.rpt", "reg_to_reg.rpt", "critical_route.rpt", "constraints.xdc",
                "auditoria.log", "complemento.log"] + [f"paths_{group}.rpt" for group in groups]
    for name in required:
        if not (WORK / name).is_file() or not (WORK / name).stat().st_size:
            raise RuntimeError(f"Missing or empty Vivado result: {name}")
    archive = RESULTS / "vivado_base.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as output:
        for path in sorted(WORK.iterdir()):
            if path.is_file() and path.suffix in (".rpt", ".csv", ".log", ".txt", ".xdc"):
                output.write(path, path.name)
    manifest["archive_sha256"] = sha(archive)
    manifest["checkpoint_sha256"] = sha(WORK / "routed.dcp")
    manifest["resultado"] = "PASS"
    manifest_path.write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")
    print(f"Archived {len(required)} required reports")


if __name__ == "__main__":
    main()

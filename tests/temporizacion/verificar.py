"""Check the final evidence and the default configuration selected for the core."""
import csv
import hashlib
import json
import re
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
RESULTS = ROOT / "Resultados"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def check():
    snapshot = RESULTS / "rtl_candidatos.zip"
    with zipfile.ZipFile(snapshot) as archive:
        previous = {name: archive.read(name) for name in archive.namelist()}
    path = "core/pipeline/RV32I_Pipe.v"
    old = b"parameter BRANCH_FAST = 0, parameter FAST_IMEM = 0, parameter FAST_DMEM = 0"
    new = b"parameter BRANCH_FAST = 2, parameter FAST_IMEM = 1, parameter FAST_DMEM = 1"
    assert previous[path].count(old) == 2
    measured = previous[path].replace(old, new)
    measured = re.sub(rb"    // Internal trap codes retain synchronous causes, reserve 12[^\r\n]*",
                      b"    // Internal trap codes retain synchronous causes, reserve 12-14 for IRQs,", measured)
    assert (REPO / path).read_bytes() == measured
    campaigns = ("comparacion_alu", "comparador_directo", "imem", "dmem",
                 "simulacion_optima", "simulacion_asincrona", "dirigidas_optima",
                 "formal_optima", "formal_comparacion_alu")
    for name in campaigns:
        directory = RESULTS / name
        info = json.loads((directory / "resumen.json").read_text(encoding="utf-8"))
        hashes = dict(info.get("sha256", info.get("fuentes_sha256", info.get("sources", {}))))
        hashes.update({"tests/pipeline/formal/"+key: value for key, value in info.get("property_hashes", {}).items()})
        for filename, digest in hashes.items():
            source = REPO / filename
            if filename in {"core/monociclo/" + module + ".v" for module in
                         ("and32", "or32", "xor32", "or1", "zero_extend_comp")} and not source.exists():
                with zipfile.ZipFile(REPO / "tests/optimizacion/Resultados/referencia.zip") as reference:
                    current = reference.read(filename)
            else:
                current = source.read_bytes()
            recorded = previous.get(filename, current)
            if digest not in (sha(current), sha(recorded)):
                raise RuntimeError(f"Source hash mismatch: {name}/{filename}")
        for key, filename in (("archive_sha256", "informes.zip"), ("evidencia_sha256", "evidencias.zip")):
            if key in info:
                assert sha((directory / filename).read_bytes()) == info[key], name
        if name.startswith("formal"):
            assert len(info["tasks"]) == (8 if name == "formal_optima" else 1)
            assert all(row["resultado"] == "PASS" for row in info["tasks"])
            with zipfile.ZipFile(directory / "evidencias.zip") as archive:
                for row in info["tasks"]:
                    assert archive.read(row["tarea"]+"/status").decode().split()[0] == "PASS"
        elif name.startswith("simulacion"):
            assert info["programas"] == 66 and info["retiros"] == 22057
            assert info["ciclos_base"] == 26932 and info["ciclos_anticipado"] == 26678
            assert info["resultado"] == "PASS"
        elif name.startswith("dirigidas"):
            for file, count in (("excepciones.csv",18),("memoria_irq.csv",21)):
                assert len(list(csv.DictReader((directory / file).open(encoding="utf-8")))) == count
            assert all(row["result"] == "PASS" for row in info["resultados"].values())
        else:
            assert info["result"] == "PASS"
    selected = next(row for row in csv.DictReader((RESULTS / "comparacion_optimizaciones.csv").open(encoding="utf-8"))
                    if row["configuracion"] == "Directo + IMEM + DMEM")
    assert float(selected["wns_ns"]) >= 0 and float(selected["whs_ns"]) >= 0
    assert int(selected["endpoints_setup"]) == int(selected["endpoints_hold"]) == 0
    mono = RESULTS / "monociclo"
    info = json.loads((mono / "resumen.json").read_text())
    assert info["passed_executions"] == 84 and info["directed_checks"] == 418
    assert info["spike_retiros_por_top"] == 12234
    assert sha((mono / "evidencias.zip").read_bytes()) == info["evidencia_sha256"]
    wrapper = json.loads((RESULTS / "wrapper/resultados_wrapper.json").read_text())
    assert len(wrapper) == 4
    assert all(row["status"] == "PASS" and row["branch_fast"] == 2 and
               row["fast_imem"] == row["fast_dmem"] == 1 for row in wrapper)
    isa = RESULTS / "isa_optima"
    info = json.loads((isa / "isa.json").read_text())
    assert len(info["checks"]) == 78 and all(row["status"] == "PASS" for row in info["checks"])
    with zipfile.ZipFile(isa / "isa.zip") as archive:
        for filename, digest in info["source_hashes"].items():
            assert sha(archive.read("cores/uis/"+filename)) == digest
        for row in info["checks"]:
            assert archive.read("cores/uis/checks/"+row["check"]+"/status").decode().split()[0] == "PASS"
    print("PASS: default configuration, 4 implementations, simulation, directed tests and formal evidence")


if __name__ == "__main__":
    check()

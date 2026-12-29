"""Extract numerical setup paths from archived Vivado reports."""
import csv
import hashlib
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
RESULTS = ROOT / "Resultados"
ARCHIVES = {
    "pipeline_base": REPO / "tests/optimizacion/Resultados/pipeline_bram",
    "pipeline_anticipado": REPO / "tests/saltos/Resultados/sintesis_bram",
    "monociclo": REPO / "tests/optimizacion/Resultados/mono_bram",
    "ibex3": REPO / "tests/optimizacion/Resultados/ibex3_sistema",
}


def extract(report, configuration, category):
    for rank, path in enumerate(re.split(r"(?=^Slack \()", report, flags=re.M)[1:], 1):
        def field(pattern):
            match = re.search(pattern, path, re.M)
            if not match:
                raise ValueError(f"Missing field: {configuration}, {category}, {rank}, {pattern}")
            return match.group(1)

        delay = re.search(r"Data Path Delay:\s*([\d.]+)ns\s*\(logic ([\d.]+)ns.*?route ([\d.]+)ns", path)
        if not delay:
            raise ValueError(f"Missing path delays: {configuration}, {category}, {rank}")
        total, logic, routing = map(float, delay.groups())
        if abs(total - logic - routing) > 0.002:
            raise ValueError("Inconsistent delay decomposition")
        yield dict(configuracion=configuration, grupo=category, orden=rank,
                   slack_ns=float(field(r"Slack \(.*?\)\s*:\s*(-?[\d.]+)")),
                   periodo_ns=float(field(r"Requirement:\s*([\d.]+)ns")),
                   inicio=field(r"Source:\s*(\S+)"),
                   fin=field(r"Destination:\s*(\S+)"),
                   retardo_ns=total, logica_ns=logic, conexion_ns=routing,
                   conexion_pct=round(100*routing/total, 3),
                   niveles=int(field(r"Logic Levels:\s*(\d+)")))


def write(path, rows):
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def plot(rows):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    selected = [row for row in rows if row["grupo"] == "registros" and row["orden"] == 1]
    names = {"pipeline_base": "Pipeline base", "pipeline_anticipado": "Pipeline anticipado",
             "monociclo": "Monociclo BRAM", "ibex3": "Ibex 3 etapas"}
    labels = [names[row["configuracion"]] for row in selected]
    logic = [row["logica_ns"] for row in selected]
    routing = [row["conexion_ns"] for row in selected]
    fig, ax = plt.subplots(figsize=(9.2, 3.9))
    ax.barh(labels, logic, color="#2c4c67", label="Lógica")
    ax.barh(labels, routing, left=logic, color="#c1cbd4", label="Interconexión")
    for index, (a, b) in enumerate(zip(logic, routing)):
        ax.text(a/2, index, f"{a:.2f}", ha="center", va="center", color="white")
        ax.text(a+b/2, index, f"{b:.2f}", ha="center", va="center", color="#243240")
        ax.text(a+b+.18, index, f"{a+b:.2f} ns", va="center")
    ax.set_xlim(0, max(row["retardo_ns"] for row in selected)+2.4)
    ax.set_xlabel("Retardo de datos de la peor ruta interna (ns)")
    ax.invert_yaxis()
    ax.legend(loc="lower center", bbox_to_anchor=(.5, 1.02), ncol=2, frameon=False)
    ax.spines[["top", "right", "left"]].set_visible(False)
    ax.grid(axis="x", alpha=.2)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(RESULTS / "retardo_interno.png", dpi=180, bbox_inches="tight")
    plt.close(fig)


def main():
    RESULTS.mkdir(exist_ok=True)
    rows = []
    for name, directory in ARCHIVES.items():
        manifest = json.loads((directory / "resumen.json").read_text(encoding="utf-8"))
        archive = directory / "informes.zip"
        assert hashlib.sha256(archive.read_bytes()).hexdigest() == manifest["archive_sha256"]
        with zipfile.ZipFile(archive) as reports:
            for filename, category in (("critical_route.rpt", "global"), ("reg_to_reg.rpt", "registros")):
                rows.extend(extract(reports.read(filename).decode(), name, category))
    write(RESULTS / "rutas_archivadas.csv", rows)
    plot(rows)

    detailed = RESULTS / "vivado_base.zip"
    if detailed.exists():
        manifest = json.loads((RESULTS / "base_repetido_fuentes.json").read_text(encoding="utf-8"))
        if hashlib.sha256(detailed.read_bytes()).hexdigest() != manifest["archive_sha256"]:
            raise RuntimeError("Detailed Vivado evidence hash mismatch")
        groups = []
        with zipfile.ZipFile(detailed) as reports:
            for name in sorted(reports.namelist()):
                if name.startswith("paths_") and name.endswith(".rpt"):
                    groups.extend(extract(reports.read(name).decode(), "pipeline_base_repetido", name[6:-4]))
            direct = list(csv.DictReader(reports.read("endpoint_groups.csv").decode().splitlines()))
        extracted = {(r["grupo"], str(r["orden"])): r for r in groups}
        if len(extracted) != len(direct):
            raise RuntimeError("Vivado path counts differ")
        for path in direct:
            row = extracted[path["group"], path["rank"]]
            if (row["inicio"] != path["start"] or row["fin"] != path["end"] or
                    abs(row["slack_ns"]-float(path["slack_ns"])) > .001 or
                    abs(row["retardo_ns"]-float(path["datapath_ns"])) > .001):
                raise RuntimeError(f"Vivado path differs: {path}")
        write(RESULTS / "rutas_por_grupo.csv", groups)
        print(f"Verified {len(groups)} grouped paths against Vivado CSV")
    print(f"Extracted {len(rows)} archived paths")


if __name__ == "__main__":
    main()

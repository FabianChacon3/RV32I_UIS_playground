"""Extract comparable measurements from the original simulation and Vivado reports."""
import csv
import hashlib
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
RESULTS = ROOT / "Resultados"
TOPS = ("RV32I", "RV32I_Pipe_IRQ")
CORES = dict(zip(TOPS, ("monociclo", "pipeline")))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(path, archive, archive_key):
    data = json.loads(path.read_text(encoding="utf-8"))
    if sha(archive) != data[archive_key]:
        raise RuntimeError(f"Evidence changed: {archive}")
    historical = (RESULTS / "flujo_sintesis_inicial.zip",
                  REPO / "tests/optimizacion/Resultados/referencia.zip")
    for name, digest in data["sha256"].items():
        if sha(REPO / name) == digest:
            continue
        for snapshot in historical:
            if snapshot.exists():
                with zipfile.ZipFile(snapshot) as original:
                    if name in original.namelist() and hashlib.sha256(original.read(name)).hexdigest() == digest:
                        break
        else:
            raise RuntimeError(f"Source changed since measurement: {name}")
    return data


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as stream:
        return list(csv.DictReader(stream))


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def usage(report, label):
    match = re.search(rf"^\|\s*{label}\*?\s*\|\s*([\d,]+)\s*\|", report, re.M)
    if not match:
        raise RuntimeError(f"Missing utilization row: {label}")
    return int(match.group(1).replace(",", ""))


def timing_summary(report):
    section = report.split("Design Timing Summary", 1)[1].split("Clock Summary", 1)[0]
    values = re.search(r"^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s+"
                       r"(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)", section, re.M)
    if not values:
        raise RuntimeError("Missing setup and hold summary")
    return float(values[1]), float(values[2]), int(values[3]), float(values[5]), float(values[6]), int(values[7])


def analyze_synthesis():
    area, timing, attempts = [], [], []
    for folder in sorted(RESULTS.glob("RV32I_*")):
        archive_path = folder / "informes.zip"
        info = manifest(folder / "resumen.json", archive_path, "archive_sha256")
        top, bits, mode = info["top"], info["bits"], info["mode"]
        attempts.append(dict(core=CORES[top], bits=bits, modo=mode, resultado=info["result"],
                             codigo=info["returncode"], informes_ausentes="; ".join(info["missing_reports"])))
        with zipfile.ZipFile(archive_path) as archive:
            files = set(archive.namelist())
            for stage in ("synth", "route"):
                path = f"utilization_{stage}.rpt"
                if path not in files:
                    continue
                report = archive.read(path).decode()
                hierarchy = archive.read(f"hierarchy_{stage}.rpt").decode()
                rows = {}
                for line in hierarchy.splitlines():
                    if line.startswith("|"):
                        cells = [cell.strip() for cell in line.strip("|").split("|")]
                        if len(cells) == 10 and cells[2].isdigit():
                            rows[cells[0]] = [int(cell) for cell in cells[2:]]
                dmem = rows.get("DataMem" if top == "RV32I" else "dmem", [0]*8)
                imem = rows.get("ins_mem" if top == "RV32I" else "imem", [0]*8)
                csrs = rows.get("csrs", [0]*8)
                area.append(dict(core=CORES[top], bits=bits, modo=mode, etapa=stage,
                                 lut=usage(report, "Slice LUTs"), lut_logica=usage(report, "LUT as Logic"),
                                 lut_memoria=usage(report, "LUT as Memory"), ff=usage(report, "Slice Registers"),
                                 bram=usage(report, "Block RAM Tile"), dsp=usage(report, "DSPs"),
                                 lut_dmem=dmem[0], ff_dmem=dmem[4], lut_imem=imem[0], ff_imem=imem[4],
                                 lut_csr=csrs[0], ff_csr=csrs[4]))
            if {"timing_route.rpt", "route.rpt", "timing.csv"} <= files:
                report = archive.read("timing_route.rpt").decode()
                route = archive.read("route.rpt").decode()
                errors = re.search(r"nets with routing errors\s*\.*\s*:\s*(\d+)", route, re.I)
                routable = re.search(r"of routable nets\s*\.*\s*:\s*(\d+)", route, re.I)
                routed = re.search(r"of fully routed nets\s*\.*\s*:\s*(\d+)", route, re.I)
                if not errors or int(errors[1]) or not routable or not routed or int(routable[1]) != int(routed[1]):
                    raise RuntimeError(f"Routing status not clean: {folder}")
                for check in ("no_clock", "unconstrained_internal_endpoints", "no_input_delay", "no_output_delay"):
                    if not re.search(rf"checking {check} \(0\)", report):
                        raise RuntimeError(f"Incomplete timing constraints ({check}): {folder}")
                wns, tns, setup_failed, whs, ths, hold_failed = timing_summary(report)
                metrics = {row["category"]: row for row in csv.DictReader(archive.read("timing.csv").decode().splitlines())}
                if abs(float(metrics["all"]["slack_ns"]) - wns) > 0.002:
                    raise RuntimeError(f"Inconsistent WNS: {folder}")
                period = float(metrics["all"]["period_ns"])
                estimate = period - wns
                reg_period = period - float(metrics["registers"]["slack_ns"])
                timing.append(dict(core=CORES[top], bits=bits, periodo_objetivo_ns=period,
                                   wns_ns=wns, tns_ns=tns, endpoints_setup=setup_failed,
                                   whs_ns=whs, ths_ns=ths, endpoints_hold=hold_failed,
                                   redes_ruteadas=int(routed[1]), errores_ruteo=int(errors[1]),
                                   periodo_estimado_ns=round(estimate, 3), fmax_estimada_mhz=round(1000/estimate, 3),
                                   wns_registros_ns=metrics["registers"]["slack_ns"],
                                   periodo_registros_ns=round(reg_period, 3), fmax_registros_mhz=round(1000/reg_period, 3),
                                   inicio=metrics["all"]["start"], fin=metrics["all"]["end"],
                                   inicio_registros=metrics["registers"]["start"], fin_registros=metrics["registers"]["end"],
                                   cumple_restricciones="SI" if wns >= 0 and whs >= 0 else "NO"))
    write_csv(RESULTS / "intentos_sintesis.csv", attempts)
    write_csv(RESULTS / "area.csv", area)
    if timing:
        write_csv(RESULTS / "temporizacion.csv", timing)
    return area, timing


def performance(timing):
    info = manifest(RESULTS / "rendimiento.json", RESULTS / "rendimiento.zip", "evidencia_sha256")
    programs = read_csv(RESULTS / "programas.csv")
    if info["resultado"] != "PASS" or len(programs) != 66 or any(row["resultado"] != "PASS" for row in programs):
        raise RuntimeError("Incomplete simulation suite")
    aggregate = []
    for group in ("riscv-tests", "dirigido", "semilla", "microbenchmark", "total"):
        selected = [row for row in programs if group == "total" or row["grupo"] == group]
        retired = sum(int(row["retiros"]) for row in selected)
        mono = sum(int(row["ciclos_monociclo"]) for row in selected)
        pipe = sum(int(row["ciclos_pipeline"]) for row in selected)
        if mono != retired:
            raise RuntimeError(f"Incorrect monocycle accounting: {group}")
        aggregate.append(dict(grupo=group, programas=len(selected), retiros=retired,
                              ciclos_monociclo=mono, ciclos_pipeline=pipe,
                              cpi_monociclo=round(mono/retired, 6), cpi_pipeline=round(pipe/retired, 6),
                              burbujas_carga=sum(int(row["burbujas_carga"]) for row in selected),
                              redirecciones=sum(int(row["redirecciones"]) for row in selected),
                              relacion_frecuencia_equilibrio=round(pipe/mono, 6)))
    write_csv(RESULTS / "cpi_agregado.csv", aggregate)
    measured = []
    for bits in sorted({row["bits"] for row in timing}):
        physical = {row["core"]: row for row in timing if row["bits"] == bits}
        if set(physical) != {"monociclo", "pipeline"}:
            continue
        compact = RESULTS / f"compacto_{bits}"
        reference = manifest(compact.with_suffix(".json"), compact.with_suffix(".zip"), "evidencia_sha256")
        rows = read_csv(compact.with_suffix(".csv"))
        if reference["resultado"] != "PASS" or len(rows) != 7:
            raise RuntimeError(f"Incomplete compact simulation: {bits}")
        mono_freq = physical["monociclo"]["fmax_registros_mhz"]
        pipe_freq = physical["pipeline"]["fmax_registros_mhz"]
        for row in rows:
            mono_ipc = int(row["retiros"]) / int(row["ciclos_monociclo"])
            pipe_ipc = int(row["retiros"]) / int(row["ciclos_pipeline"])
            mono_mips = mono_freq * mono_ipc
            pipe_mips = pipe_freq * pipe_ipc
            measured.append(dict(programa=row["programa"], bits=bits, cpi_monociclo=float(row["cpi_monociclo"]),
                                 cpi_pipeline=float(row["cpi_pipeline"]), mhz_monociclo=mono_freq,
                                 mhz_pipeline=pipe_freq, mips_monociclo_estimadas=round(mono_mips, 3),
                                 mips_pipeline_estimadas=round(pipe_mips, 3), aceleracion_estimada=round(pipe_mips/mono_mips, 3),
                                 mips_monociclo_con_io=round(physical["monociclo"]["fmax_estimada_mhz"]*mono_ipc, 3),
                                 mips_pipeline_con_io=round(physical["pipeline"]["fmax_estimada_mhz"]*pipe_ipc, 3)))
    if measured:
        write_csv(RESULTS / "rendimiento_estimado.csv", measured)
    return aggregate, measured


def plot(area, measured):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    micro = read_csv(RESULTS / "microbenchmarks.csv")
    labels = ["ALU\nindep.", "ALU\nRAW", "LW\nindep.", "LW\nRAW", "Branch\nno tomado", "Branch\ntomado", "JALR\nRAW"]
    colors = ("#31588a", "#d57836")
    fig, axes = plt.subplots(1, 3 if measured else 2, figsize=(15 if measured else 11, 5.1), layout="constrained")
    isolated = {row["core"]: row for row in area if row["modo"] == "isolated" and row["etapa"] == "synth"}
    axes[0].bar([0, 1], [isolated[core]["lut"] for core in CORES.values()], width=.34, color=colors[0], label="LUT")
    axes[0].bar([.35, 1.35], [isolated[core]["ff"] for core in CORES.values()], width=.34, color=colors[1], label="FF")
    axes[0].set_xticks([.175, 1.175], ["Monociclo", "Pipeline"])
    axes[0].set_title("Lógica aislada (64 KiB de mapa)")
    axes[0].legend(frameon=False)
    for container in axes[0].containers:
        axes[0].bar_label(container, padding=3, fontsize=9)
    x = list(range(len(micro)))
    axes[1].bar([v-.19 for v in x], [float(row["cpi_monociclo"]) for row in micro], width=.38, color=colors[0], label="Monociclo")
    axes[1].bar([v+.19 for v in x], [float(row["cpi_pipeline"]) for row in micro], width=.38, color=colors[1], label="Pipeline")
    axes[1].set_xticks(x, labels, fontsize=8)
    axes[1].set_title("CPI medido en RTL")
    axes[1].set_ylabel("Ciclos por instrucción")
    axes[1].legend(frameon=False)
    if measured:
        bits = max(row["bits"] for row in measured)
        rows = [row for row in measured if row["bits"] == bits]
        axes[2].bar(x, [row["aceleracion_estimada"] for row in rows], color=colors[1], width=.65)
        axes[2].axhline(1, color=colors[0], linestyle="--", linewidth=1.5, label="Igual rendimiento")
        axes[2].set_xticks(x, labels, fontsize=8)
        axes[2].set_title(f"Aceleración interna estimada · {2**bits} B por memoria")
        axes[2].set_ylabel("Rendimiento pipeline / monociclo")
        axes[2].legend(frameon=False, fontsize=8)
    for axis in axes:
        axis.spines[["top", "right"]].set_visible(False)
        axis.grid(axis="y", alpha=.23)
        axis.set_axisbelow(True)
    fig.suptitle("RV32I UIS · comparación microarquitectónica", fontsize=15, fontweight="bold")
    fig.savefig(RESULTS / "comparacion.png", dpi=175)
    plt.close(fig)


if __name__ == "__main__":
    area, timing = analyze_synthesis()
    aggregate, measured = performance(timing)
    plot(area, measured)
    print(f"{len(area)} filas de recursos, {len(timing)} informes de temporización, {len(measured)} estimaciones de rendimiento")

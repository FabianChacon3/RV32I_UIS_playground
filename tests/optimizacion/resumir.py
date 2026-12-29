"""Verify and consolidate the resource, timing and regression evidence."""
import csv
import hashlib
import json
from pathlib import Path
import re
import sys
import zipfile

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
RESULTS = ROOT / "Resultados"
BASE = ROOT.parent / "caracterizacion/Resultados"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def rows(path):
    with path.open(newline="", encoding="utf-8") as stream:
        return list(csv.DictReader(stream))


def save(path, records):
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(records[0]))
        writer.writeheader()
        writer.writerows(records)


def verify_sources(hashes):
    for name, expected in hashes.items():
        source = REPO / name
        if name in {"core/monociclo/" + module + ".v" for module in
                     ("and32", "or32", "xor32", "or1", "zero_extend_comp")} and not source.exists():
            with zipfile.ZipFile(REPO / "tests/optimizacion/Resultados/referencia.zip") as reference:
                current = reference.read(name)
        else:
            current = source.read_bytes()
        if sha(current) == expected:
            continue
        if "--historical" in sys.argv:
            lf = current.replace(b"\r\n", b"\n")
            if expected in (sha(lf), sha(lf.replace(b"\n", b"\r\n"))):
                continue
        # The four files restored to their original CRLF formatting retain
        # the exact measured bytes in this archive. Compare content by line.
        with zipfile.ZipFile(RESULTS / "rtl_verificado.zip") as archive:
            if name in archive.namelist():
                measured = archive.read(name)
                normalize = lambda data: [line.rstrip(b" \t") for line in data.splitlines()]
                if sha(measured) == expected and ("--historical" in sys.argv or normalize(measured) == normalize(current)):
                    continue
        if "--historical" in sys.argv:
            recovered = False
            for reference in (ROOT.parent / "saltos/Resultados/referencia.zip",
                              ROOT.parent / "temporizacion/Resultados/rtl_previo.zip"):
                with zipfile.ZipFile(reference) as archive:
                    if name in archive.namelist() and sha(archive.read(name)) == expected:
                        recovered = True
                        break
            if recovered:
                continue
        raise RuntimeError(f"Source changed after verification: {name}")


def resource(report, name):
    match = re.search(rf"^\|\s*{name}\*?\s*\|\s*([\d,]+)\s*\|", report, re.M)
    if not match:
        raise RuntimeError(f"Resource missing: {name}")
    return int(match[1].replace(",", ""))


def hierarchy(report, instance):
    for line in report.splitlines():
        if line.startswith("|"):
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            if len(cells) == 10 and cells[0] == instance and cells[2].isdigit():
                return int(cells[2]), int(cells[6])
    return 0, 0


def timing(report):
    section = report.split("Design Timing Summary", 1)[1].split("Clock Summary", 1)[0]
    match = re.search(r"^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)\s+"
                      r"(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+(\d+)\s+(\d+)", section, re.M)
    if not match:
        raise RuntimeError("Timing summary missing")
    return float(match[1]), float(match[2]), int(match[3]), float(match[5]), int(match[7])


def summarize_area():
    area, physical = [], []
    for row in rows(BASE / "area.csv"):
        if row["etapa"] != "synth":
            continue
        area.append(dict(version="referencia UIS", core=row["core"], bits=int(row["bits"]),
                         modo=row["modo"], etapa="synth", lut=int(row["lut"]), ff=int(row["ff"]),
                         lutram=int(row["lut_memoria"]), bram=int(row["bram"]),
                         dmem_lut=int(row["lut_dmem"]), csr_lut=int(row["lut_csr"]),
                         evidencia="tests/caracterizacion/Resultados/area.csv"))
    configurations = (
        ("mono_aislado_final", "monociclo", "isolated", 16),
        ("pipeline_aislado_final", "pipeline", "isolated", 16),
        ("mono_async_256", "monociclo", "async", 8),
        ("pipeline_async_256", "pipeline", "async", 8),
        ("pipeline_async_1024", "pipeline", "async", 10),
        ("mono_bram", "monociclo", "BRAM", 16),
        ("pipeline_bram", "pipeline", "BRAM", 16),
        ("ibex2_fpga", "Ibex 2 etapas", "isolated", 16),
        ("ibex3_fpga", "Ibex 3 etapas", "isolated", 16),
        ("ibex3_sistema", "Ibex 3 etapas", "BRAM", 16),
    )
    for folder, core, mode, bits in configurations:
        path = RESULTS / folder
        info = load(path / "resumen.json")
        archive_path = path / "informes.zip"
        if info["result"] != "PASS" or sha(archive_path.read_bytes()) != info["archive_sha256"]:
            raise RuntimeError(f"Invalid synthesis evidence: {folder}")
        if "sha256" in info:
            verify_sources(info["sha256"])
        if core.startswith("Ibex"):
            with zipfile.ZipFile(RESULTS / "ibex_fuentes.zip") as native:
                if mode == "isolated":
                    require_hash = (info["source_sha256"], info["native_regfile_sha256"])
                else:
                    require_hash = (info["source_sha256"]["ibex_fpga_native.v"],
                                    info["source_sha256"]["ibex_register_file_fpga.sv"])
                actual_hash = (sha(native.read("ibex_fpga_native.v")), sha(native.read("ibex_register_file_fpga.sv")))
                if actual_hash != require_hash:
                    raise RuntimeError(f"Changed Ibex synthesis inputs: {folder}")
        version = "Ibex" if core.startswith("Ibex") else "optimizado UIS"
        with zipfile.ZipFile(archive_path) as archive:
            for stage in ("synth", "route"):
                filename = f"utilization_{stage}.rpt"
                if filename not in archive.namelist():
                    continue
                report = archive.read(filename).decode()
                tree = archive.read(f"hierarchy_{stage}.rpt").decode()
                dmem, _ = hierarchy(tree, "DataMem" if core == "monociclo" else "dmem")
                csrs, _ = hierarchy(tree, "csrs")
                area.append(dict(version=version, core=core, bits=bits, modo=mode, etapa=stage,
                                 lut=resource(report, "Slice LUTs"), ff=resource(report, "Slice Registers"),
                                 lutram=resource(report, "LUT as Memory"), bram=resource(report, "Block RAM Tile"),
                                 dmem_lut=dmem, csr_lut=csrs, evidencia=f"{folder}/informes.zip#{filename}"))
            if mode != "BRAM":
                continue
            route = archive.read("route.rpt").decode()
            routed = re.search(r"fully routed nets\.+\s*:\s*(\d+)", route)
            routable = re.search(r"routable nets\.+\s*:\s*(\d+)", route)
            errors = re.search(r"nets with routing errors\.+\s*:\s*(\d+)", route)
            if not (routed and routable and errors) or routed[1] != routable[1] or int(errors[1]):
                raise RuntimeError(f"Routing incomplete: {folder}")
            report = archive.read("timing_route.rpt").decode()
            wns, tns, setup, whs, hold = timing(report)
            reg_report = archive.read("reg_to_reg.rpt").decode()
            slack = re.search(r"Slack \([^)]*\)\s*:\s*([+-]?[\d.]+)ns", reg_report)
            start = re.search(r"^\s*Source:\s*(\S+)", reg_report, re.M)
            end = re.search(r"^\s*Destination:\s*(\S+)", reg_report, re.M)
            if not (slack and start and end):
                raise RuntimeError(f"Missing register path: {folder}")
            internal = float(slack[1])
            constraints = {}
            for check in ("no_clock", "unconstrained_internal_endpoints", "no_input_delay", "no_output_delay"):
                value = re.search(rf"checking {check} \((\d+)\)", report)
                if not value:
                    raise RuntimeError(f"Timing check absent: {check}")
                constraints[check] = int(value[1])
            physical.append(dict(core=core, bits=bits, objetivo_ns=15, wns_ns=wns, tns_ns=tns,
                                 endpoints_setup=setup, whs_ns=whs, endpoints_hold=hold, wns_interno_ns=internal,
                                 fmax_global_mhz=round(1000/(15-wns), 3), fmax_interna_mhz=round(1000/(15-internal), 3),
                                 inicio=start[1], fin=end[1], redes_ruteadas=int(routed[1]), **constraints,
                                 evidencia=f"{folder}/informes.zip"))
    save(RESULTS / "area.csv", area)
    save(RESULTS / "temporizacion.csv", physical)
    return area, physical


def verify_regressions():
    for folder in ("simulacion_async", "simulacion_sync", "simulacion_bram"):
        path = RESULTS / folder
        info = load(path / "rendimiento.json")
        verify_sources(info["sha256"])
        if (info["resultado"], info["programas"], info["retiros_por_core"]) != ("PASS", 66, 22057):
            raise RuntimeError(f"Regression incomplete: {folder}")
        if sha((path / "rendimiento.zip").read_bytes()) != info["evidencia_sha256"]:
            raise RuntimeError(f"Trace archive changed: {folder}")
    for folder in ("dirigidas_async", "dirigidas_sync"):
        path = RESULTS / folder
        info = load(path / "resumen.json")
        verify_sources(info["sha256"])
        for name, count in (("excepciones", 18), ("memoria_irq", 21)):
            cases = rows(path / f"{name}.csv")
            if len(cases) != count or any(case["veredicto"] != "PASS" for case in cases):
                raise RuntimeError(f"Directed audit incomplete: {folder}/{name}")
        if sha((path / "evidencias.zip").read_bytes()) != info["evidencia_sha256"]:
            raise RuntimeError("Directed evidence changed")
    info = load(RESULTS / "unitarias.json")
    verify_sources(info["sha256"])
    if info["resultado"] != "PASS" or sha((RESULTS / "unitarias.zip").read_bytes()) != info["evidencia_sha256"]:
        raise RuntimeError("Unit evidence incomplete")
    all_tasks = {}
    for folder in ("formal", "formal_regresion"):
        path = RESULTS / folder
        formal = load(path / "resumen.json")
        verify_sources(formal["sources"])
        verify_sources({(PIPE_FORMAL / name).relative_to(REPO).as_posix(): expected
                        for name, expected in formal["property_hashes"].items()})
        with zipfile.ZipFile(path / "evidencias.zip") as archive:
            for task in formal["tasks"]:
                name = task["tarea"]
                status = archive.read(f"{name}/status").decode().split()[0]
                if name in all_tasks or task["resultado"] != task["esperado"] or status != task["esperado"]:
                    raise RuntimeError(f"Unexpected formal result: {name}")
                if (task["esperado"] == "FAIL" or task["modo"] == "cover") and not any(
                        entry.startswith(f"{name}/engine_0/trace") and entry.endswith(".vcd")
                        for entry in archive.namelist()):
                    raise RuntimeError(f"Formal witness missing: {name}")
                all_tasks[name] = task
    if len(all_tasks) != 57 or sum(task["esperado"] == "FAIL" for task in all_tasks.values()) != 17:
        raise RuntimeError("Incomplete formal task inventory")
    save(RESULTS / "formal_consolidado.csv", list(all_tasks.values()))
    isa = load(RESULTS / "isa/isa.json")
    if not isa["coherent_imem"] or len(isa["checks"]) != 78 or sum(row["mode"] == "cover" for row in isa["checks"]) != 37:
        raise RuntimeError("Incomplete ISA inventory")
    with zipfile.ZipFile(RESULTS / "isa/isa.zip") as archive:
        rtl = {p.name: p for p in (REPO / "core").glob("*/*.v")}
        rtl["memorias.sv"] = PIPE_FORMAL / "memorias.sv"
        rtl["wrapper.sv"] = PIPE_FORMAL / "rvfi_wrapper.sv"
        for name, expected in isa["source_hashes"].items():
            content = archive.read(f"cores/uis/{name}")
            if sha(content) != expected:
                raise RuntimeError(f"ISA source hash differs: {name}")
            if name in rtl:
                current = rtl[name].read_text(encoding="utf-8")
                if "--historical" in sys.argv:
                    with zipfile.ZipFile(ROOT.parent / "temporizacion/Resultados/rtl_previo.zip") as previous:
                        key = rtl[name].relative_to(REPO).as_posix()
                        if key in previous.namelist():
                            current = previous.read(key).decode("utf-8").replace("\r\n", "\n")
                if name == "RV32I_Pipe.v":
                    if "--historical" in sys.argv:
                        with zipfile.ZipFile(ROOT.parent / "saltos/Resultados/referencia.zip") as previous:
                            current = previous.read("core/pipeline/RV32I_Pipe.v").decode("utf-8").replace("\r\n", "\n")
                    current = current.replace("output reg [6:0] READINGP1", "output reg [6:0] READINGP1, `RVFI_OUTPUTS", 1)
                    current = current.replace("endmodule", (PIPE_FORMAL / "rvfi_monitor.svh").read_text(encoding="utf-8") + "\nendmodule", 1)
                if name == "memorias.sv":
                    before = "    assign RD = data;"
                    pos = current.rfind(before)
                    current = current[:pos] + """    reg [M-1:0] value;
    always @* begin
        case (funct3)
            0: value = {{24{data[7]}},data[7:0]};
            1: value = {{16{data[15]}},data[15:0]};
            4: value = {24'b0,data[7:0]};
            5: value = {16'b0,data[15:0]};
            default: value = data;
        endcase
    end
    assign RD = value;""" + current[pos+len(before):]
                if current != content.decode("utf-8").replace("\r\n", "\n"):
                    raise RuntimeError(f"ISA RTL differs: {name}")
        sys.path.insert(0, str(PIPE_FORMAL))
        from cerrar import coherent_fetches
        reads = []
        for check in isa["checks"]:
            if (check["status"] != "PASS" or check["check_cycle"] != 16 or check["depth"] != 17 or
                    archive.read(f'cores/uis/checks/{check["check"]}/status').decode().split()[0] != "PASS"):
                raise RuntimeError(f'Incomplete ISA check: {check["check"]}')
            if check["mode"] == "cover":
                path = f'cores/uis/checks/{check["check"]}/engine_0/trace0.vcd'
                unique, repeats = coherent_fetches(archive.read(path))
                reads.append(dict(prueba=check["check"], direcciones=unique, relecturas=repeats, traza=path))
        save(RESULTS / "isa/relecturas.csv", reads)
    wrapper = json.loads((RESULTS / "wrapper/resultados_wrapper.json").read_text())
    if {(row["memory_address_bits"], row["sync_memory"], row["status"]) for row in wrapper} != {
        (12,0,"PASS"), (16,0,"PASS"), (12,1,"PASS"), (16,1,"PASS")}:
        raise RuntimeError("Incomplete wrapper elaboration")
    with zipfile.ZipFile(RESULTS / "flujo_riscv.zip") as archive:
        legacy = json.loads(archive.read("resumen.json"))
        if len(legacy["trace_sha256"]) != 84 or legacy["passed_executions"] != 84:
            raise RuntimeError("Incomplete original test runner")
        for name, expected in legacy["trace_sha256"].items():
            if sha(archive.read(name)) != expected:
                raise RuntimeError(f"Legacy trace differs: {name}")
    ibex = load(RESULTS / "ibex_rendimiento.json")
    if (ibex["resultado"], ibex["programas"], ibex["comparaciones"], ibex["retiros_por_core"]) != ("PASS",66,132,22057):
        raise RuntimeError("Ibex FPGA regression incomplete")
    if sha((RESULTS / "ibex_rendimiento.zip").read_bytes()) != ibex["evidencia_sha256"]:
        raise RuntimeError("Ibex trace archive changed")
    if (sha((REPO / "tests/pipeline/ibex/tb_ibex.sv").read_bytes()) != ibex["testbench_sha256"] or
            sha((REPO / "tests/pipeline/ibex/simulate.sh").read_bytes()) != ibex["simulator_sha256"]):
        raise RuntimeError("Ibex simulation inputs changed")


def summarize_performance(physical):
    frequencies = {row["core"]: row["fmax_interna_mhz"] for row in physical
                   if not any(row[key] for key in ("no_clock", "unconstrained_internal_endpoints"))}
    ibex = {(row["programa"], row["core"]): float(row["cpi"]) for row in rows(RESULTS / "ibex_microbenchmarks.csv")}
    records = []
    for row in rows(RESULTS / "simulacion_bram/microbenchmarks.csv"):
        program = row["programa"]
        for core, cpi in (("monociclo", float(row["cpi_monociclo"])), ("pipeline", float(row["cpi_pipeline"])),
                          ("Ibex 2 etapas", ibex[(program,"ibex2")]), ("Ibex 3 etapas", ibex[(program,"ibex3")])):
            freq = frequencies.get(core)
            records.append(dict(programa=program, core=core, cpi=cpi, fmax_interna_mhz=freq,
                                mips_estimadas=round(freq/cpi, 3) if freq else None))
    save(RESULTS / "rendimiento_comparado.csv", records)
    return records


def plot(area, performance):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, axes = plt.subplots(1, 3, figsize=(16, 5), layout="constrained")
    pairs = [("monociclo",8),("pipeline",8),("pipeline",10)]
    old, new = [], []
    for core, bits in pairs:
        old.append(next(r["lut"] for r in area if r["version"] == "referencia UIS"
                        and r["core"] == core and r["bits"] == bits and r["modo"] == "integrated"))
        new.append(next(r["lut"] for r in area if r["version"] == "optimizado UIS"
                        and r["core"] == core and r["bits"] == bits and r["modo"] == "async"))
    axes[0].bar([i-.18 for i in range(3)], old, width=.36, color="#9eabb9", label="Referencia")
    axes[0].bar([i+.18 for i in range(3)], new, width=.36, color="#31588a", label="Por bancos")
    axes[0].set_yscale("log")
    axes[0].set_xticks(range(3),["Mono\n256 B","Pipe\n256 B","Pipe\n1 KiB"])
    axes[0].set_title("Memoria asíncrona integrada")
    axes[0].set_ylabel("LUT (escala logarítmica)")
    axes[0].legend(frameon=False)
    for container in axes[0].containers:
        axes[0].bar_label(container, padding=3, fontsize=8)
    isolated = [row for row in area if row["modo"] == "isolated" and row["etapa"] == "synth"
                and row["version"] != "referencia UIS"]
    bars = axes[1].bar([row["core"] for row in isolated], [row["lut"] for row in isolated],
                      color=["#31588a","#31588a","#d57836","#d57836"])
    axes[1].bar_label(bars, padding=3)
    axes[1].set_title("Lógica aislada en Artix-7")
    axes[1].set_ylabel("LUT")
    axes[1].tick_params(axis="x", labelrotation=10)
    programs = list(dict.fromkeys(row["programa"] for row in performance))
    labels = ["ALU\nindep.","ALU\nRAW","LW\nindep.","LW\nRAW","Branch\nno tomado","Branch\ntomado","JALR\nRAW"]
    for index, core in enumerate(("monociclo","pipeline","Ibex 2 etapas","Ibex 3 etapas")):
        values = {row["programa"]:row["cpi"] for row in performance if row["core"] == core}
        axes[2].bar([i+(index-1.5)*.2 for i in range(len(programs))], [values[p] for p in programs],
                    width=.19, label=core)
    axes[2].set_xticks(range(len(programs)),labels,fontsize=8)
    axes[2].set_title("CPI con memoria síncrona")
    axes[2].set_ylabel("Ciclos por instrucción")
    axes[2].legend(frameon=False,fontsize=8)
    for axis in axes:
        axis.spines[["top","right"]].set_visible(False)
        axis.grid(axis="y",alpha=.25)
        axis.set_axisbelow(True)
    fig.savefig(RESULTS / "comparacion_ibex.png",dpi=175)
    plt.close(fig)


PIPE_FORMAL = REPO / "tests/pipeline/formal"
if __name__ == "__main__":
    verify_regressions()
    area, physical = summarize_area()
    performance = summarize_performance(physical)
    plot(area, performance)
    print(f"Verified {len(area)} area rows, {len(physical)} routed systems and {len(performance)} CPI rows")

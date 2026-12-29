"""Validate the final verification evidence and create the closure matrix."""
import argparse
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
from zipfile import ZIP_DEFLATED, ZipFile

from run import MACHINE_MUTATIONS, REPO, ROOT, RVFI_WIDTHS


CONTROL = {
    "irq": ("Prioridad y máscaras de las tres IRQ", "Entradas combinacionales libres"),
    "hazards": ("Reenvío y bloqueo por dependencia de carga", "Entradas combinacionales libres"),
    "csr": ("Reset, escrituras, reenvío y entrada a trap en CSR", "Banco de CSR independiente"),
    "ram": ("Conservación del último byte escrito", "RAM real, byte arbitrario dentro del mapa"),
    "pipeline": ("Avance, cancelación, dependencias y efectos precisos", "Reset inicial, respuestas de memoria libres"),
    "pipeline_bmc": ("Avance, cancelación, dependencias y efectos precisos", "Reset inicial, respuestas de memoria libres"),
    "irq_latency": ("IRQ registrada en W en hasta cuatro ciclos", "Ejecución activa, sin excepciones competidoras"),
    "instruction": ("Seguimiento de instrucción y efectos en destinos reales", "Reset inicial, instrucción seguida arbitraria, memorias abstractas"),
    "csr_instructions": ("Operaciones CSR, MRET, FENCE, ECALL y EBREAK", "Reset inicial, memorias abstractas, modo M"),
    "rvfi_traps": ("Metadatos RVFI de excepción e interrupción", "Reset inicial, memorias abstractas"),
    "rvfi_retire": ("Operandos, destino y campos de memoria de RVFI", "Reset inicial, memorias abstractas"),
    "irq_handler": ("Primer retiro válido del manejador en hasta tres ciclos desde W", "Ejecución activa, IRQ elegible y manejador válido sin fallos"),
    "pipeline_dmem": ("Escritura por byte, lectura y extensión de cargas", "DMEM real, instrucciones abstractas, reset inicial"),
    "machine_events": ("Prioridad de eventos, primer byte inválido, CSR y MMIO", "Reset inicial, respuestas de memoria libres, modo M"),
    "imem": ("Conservación de palabras y límites de escritura", "IMEM real con contenido inicial libre"),
    "pipeline_imem": ("Cargador, alineación y transferencia de instrucciones", "IMEM real con contenido inicial libre, datos abstractos, reset inicial"),
}
MUTATIONS = {
    "mut_irq": "Prioridad incorrecta de interrupciones",
    "mut_stall": "Pérdida del bloqueo por dependencia de carga",
    "mut_forward": "Prioridad del dato antiguo",
    "mut_flush": "Instrucción joven conservada después de un salto",
    "mut_partial_store": "Escritura parcial fuera de una región",
    "mut_instruction_ram": "Escritura RAM de instrucción cancelada",
    "mut_instruction_csr": "Escritura CSR de instrucción cancelada",
    "mut_rvfi_trap_pc": "PC siguiente incorrecto en RVFI durante excepción",
    "mut_rvfi_store_byte": "Byte de escritura desplazado en RVFI",
    "mut_rvfi_operand": "Operando sin reenvío en RVFI",
    "mut_rvfi_illegal_source": "Lectura de registro espuria en RVFI",
    "mut_mret_restore": "MRET pierde la habilitación de IRQ",
    "mut_fault_address": "Dirección inicial del acceso usada como mtval",
    "mut_irq_csr_bypass": "Habilitación global de IRQ sin reenvío CSR",
    "mut_imem_alias": "Escritura fuera del mapa modifica IMEM baja",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_csv(path):
    with path.open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def coherent_fetches(vcd):
    """Read IMEM address and response from each complete VCD clock sample."""
    scopes, signals, frame, words = [], {}, {}, {}
    repeats = 0
    for line in vcd.decode().splitlines() + ["#end"]:
        fields = line.split()
        if fields[:1] == ["$scope"]:
            scopes.append(fields[2])
        elif fields[:1] == ["$upscope"]:
            scopes.pop()
        elif fields[:1] == ["$var"] and scopes[-1:] == ["imem"] and fields[4] in ("A", "RD"):
            signals[fields[3]] = fields[4]
        elif line.startswith("#"):
            if set(frame) == {"A", "RD"} and frame["A"] < 65536 and frame["A"] % 4 == 0:
                address, word = frame["A"], frame["RD"]
                if address in words:
                    require(words[address] == word, f"Conflicting IMEM words at {address:#x}")
                    repeats += 1
                words[address] = word
            frame.clear()
        elif line.startswith("b") and len(fields) == 2 and fields[1] in signals:
            frame[signals[fields[1]]] = int(fields[0][1:], 2)
    require(len(signals) == 2 and words, "Missing IMEM samples in cover trace")
    return len(words), repeats


def write_csv(path, rows):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", type=Path, default=ROOT / "Resultados/fase5")
    parser.add_argument("--audit-build", type=Path, help="Run directory printed by pipeline/run.py --audit")
    parser.add_argument("--simulation-build", type=Path, help="Pipeline run directory printed by validar_monitor.py")
    parser.add_argument("--directed-results", type=Path, default=ROOT / "Resultados/fase4")
    parser.add_argument("--reference-rtl", type=Path, help="Archived source tree corresponding to the historical phase-5 evidence")
    args = parser.parse_args()
    def source_bytes(path):
        if args.reference_rtl:
            name = path.relative_to(REPO).as_posix()
            with ZipFile(args.reference_rtl) as reference:
                return reference.read(name)
        return path.read_bytes()

    def source_text(path):
        return source_bytes(path).decode("utf-8").replace("\r\n", "\n")

    result = args.results
    previous = args.directed_results
    if args.audit_build:
        result.mkdir(parents=True, exist_ok=True)
        with ZipFile(result / "auditoria.zip", "w", ZIP_DEFLATED) as archive:
            for variant in ("original", "actual"):
                for name in ("comprobaciones.csv", "ciclos.csv", "ondas.wdb", "compile.txt", "compile_bench.txt",
                             "elaborate.txt", "simulate.txt", "waves.tcl"):
                    archive.write(args.audit_build / variant / name, f"{variant}/{name}")
    if args.simulation_build:
        target = result / "simulacion"
        target.mkdir(parents=True, exist_ok=True)
        for name in ("resultados.csv", "resultados_ibex.csv", "resumen.json", "resumen_ibex.json",
                     "microarquitectura.csv", "trazas.zip", "evidencias_ibex.zip"):
            shutil.copyfile(args.simulation_build / name, target / name)
    rows = []

    def add(group, check, scope, assumptions, method, depth, verdict, evidence):
        rows.append(dict(grupo=group, prueba=check, alcance=scope, supuestos=assumptions, metodo=method,
                         profundidad=depth, resultado=verdict, evidencia=evidence))

    control = read_json(result / "control/resumen.json")
    for name, expected in control["sources"].items():
        require(digest(source_bytes(REPO / name)) == expected, f"RTL differs: {name}")
    for name, expected in control["property_hashes"].items():
        require(digest(source_bytes(ROOT / name)) == expected, f"Property differs: {name}")
    rtl_paths = {Path(name).name: REPO / name for name in control["sources"]}
    tasks = control["tasks"]
    require(len(tasks) == 46 and len({t["tarea"] for t in tasks}) == 46 and
            sum(t["esperado"] == "PASS" for t in tasks) == 31, "Incomplete control inventory")
    with ZipFile(result / "control/evidencias.zip") as archive:
        for task in tasks:
            name, mode, depth = task["tarea"], task["modo"], task["profundidad"]
            require(task["resultado"] == task["esperado"] == archive.read(f"{name}/status").decode().split()[0], name)
            if name in MUTATIONS:
                require(f"{name}/engine_0/trace.vcd" in archive.namelist(), f"Missing counterexample: {name}")
                add("Control negativo", name, MUTATIONS[name], "Una modificación deliberada en una copia temporal",
                    "BMC", depth, "ERROR DETECTADO", f"control/evidencias.zip#{name}/engine_0/trace.vcd")
            else:
                scope, assumptions = CONTROL[name.removesuffix("_cover")]
                method, verdict = {"prove": ("Inducción", "DEMOSTRADA"), "bmc": ("BMC", "VERIFICADA"),
                                   "cover": ("Alcanzabilidad", "ALCANZADA")}[mode]
                add("Control", name, scope, assumptions, method, depth, verdict, f"control/evidencias.zip#{name}/status")

    isa = read_json(result / "isa/isa.json")
    original_isa = read_json(ROOT / "Resultados/fase3/isa_coherente/isa.json")
    require(isa["coherent_imem"] and {c["check"] for c in isa["checks"]} == {c["check"] for c in original_isa["checks"]},
            "ISA inventory differs from phase 3")
    require(len(isa["checks"]) == 78 and sum(c["mode"] == "cover" for c in isa["checks"]) == 37, "Incomplete ISA inventory")
    reads = []
    with ZipFile(result / "isa/isa.zip") as archive:
        for name, expected in isa["source_hashes"].items():
            archived = archive.read(f"cores/uis/{name}")
            require(digest(archived) == expected, f"ISA source hash differs: {name}")
            if name in rtl_paths:
                source = source_text(rtl_paths[name])
                if name == "RV32I_Pipe.v":
                    source = source.replace("output reg [6:0] READINGP1", "output reg [6:0] READINGP1, `RVFI_OUTPUTS", 1)
                    source = source.replace("endmodule", source_text(ROOT / "rvfi_monitor.svh") + "\nendmodule", 1)
                require(archived.decode("utf-8").replace("\r\n", "\n") == source, f"ISA RTL differs: {name}")
        for check in isa["checks"]:
            name = check["check"]
            directory = f"cores/uis/checks/{name}"
            require(check["status"] == "PASS" and check["check_cycle"] == 16 and check["depth"] == 17 and
                    archive.read(f"{directory}/status").decode().split()[0] == "PASS", name)
            cover = check["mode"] == "cover"
            if cover:
                trace = f"{directory}/engine_0/trace0.vcd"
                unique, repeats = coherent_fetches(archive.read(trace))
                reads.append(dict(prueba=name, direcciones=unique, relecturas=repeats, traza=trace))
            add("ISA", name, "Semántica RV32I y consistencia RVFI", "IMEM coherente por dirección, DMEM abstracta, IRQ y cargador inactivos",
                "Alcanzabilidad" if cover else "BMC", 17, "ALCANZADA" if cover else "VERIFICADA", f"isa/isa.zip#{directory}/status")
    write_csv(result / "isa/relecturas.csv", reads)

    sim = read_json(result / "simulacion/resumen.json")
    ibex = read_json(result / "simulacion/resumen_ibex.json")
    for name, expected in sim["rtl_sha256"].items():
        if name.startswith("core/"):
            require(control["sources"][name] == expected, f"Simulation RTL differs: {name}")
        else:
            source = source_text(REPO / "core/pipeline/RV32I_Pipe.v")
            ports = ", ".join(f"output [{width-1}:0] rvfi_{field}" for field, width in RVFI_WIDTHS.items())
            source = source.replace("output reg [6:0] READINGP1", "output reg [6:0] READINGP1, " + ports, 1)
            source = source.replace("endmodule", source_text(ROOT / "rvfi_monitor.svh") + "\nendmodule", 1)
            require(expected in (digest(source.encode()), digest(source.replace("\n", "\r\n").encode())), "Simulation monitor differs")
    require(digest((result / "simulacion/trazas.zip").read_bytes()) == sim["traces_sha256"], "Spike trace hash differs")
    require(digest((result / "simulacion/evidencias_ibex.zip").read_bytes()) == ibex["evidence_sha256"], "Ibex trace hash differs")
    comparison = read_csv(result / "simulacion/resultados_ibex.csv")
    programs = read_csv(result / "simulacion/resultados.csv")
    require(len(programs) == len(comparison) == sim["programs"] == ibex["programs"] == 66, "Program count differs")
    require(sum(int(p["retired"]) for p in programs) == sim["all_retired"] == ibex["architectural_instructions_per_core"] == 22057,
            "Retirement count differs")
    for program, refs in zip(programs, comparison, strict=True):
        require(program["program"] == refs["program"] and program["retired"] == refs["retired"] and
                all(refs[k] == "PASS" for k in ("uis", "ibex2", "ibex3")) and program["result"] == "PASS", program["program"])
        add("Simulación diferencial", program["program"], f"{program['retired']} retiros comparados", "Mismo programa en XSim, Spike, Ibex 2 y 3 etapas",
            "Comparación por retiro", program["cycles"], "APROBADA", "simulacion/resultados_ibex.csv")
    require(set(sim["negative_checks"]) == {"no_flush", "no_load_stall", "old_value_priority"}, "Incomplete simulation negative checks")
    with ZipFile(result / "simulacion/trazas.zip") as archive:
        for name, failure in sim["negative_checks"].items():
            path = f"negative/{name}.log"
            require(failure in archive.read(path).decode(errors="replace"), name)
            add("Control negativo en XSim", name, failure, "Una modificación deliberada del RTL",
                "Simulación", "", "ERROR DETECTADO", f"simulacion/trazas.zip#{path}")

    for label, count in (("excepciones", 18), ("memoria_irq", 21)):
        filename = f"monitor_{label}.csv"
        directed = read_csv(previous / filename)
        require(len(directed) == count, filename)
        for case in directed:
            require(case["veredicto"] == "PASS", case["escenario"])
            evidence = Path(os.path.relpath(previous / filename, result)).as_posix()
            add("Simulación dirigida", case["escenario"], label, "Caso dirigido y monitor RVFI en XSim",
                "Simulación", case["ciclo"], "APROBADA", evidence)

    wrapper = read_json(result / "wrapper/resultados_wrapper.json")
    require({r["memory_address_bits"] for r in wrapper} == {12, 16}, "Incomplete wrapper inventory")
    for variant in wrapper:
        require(variant["status"] == "PASS", "Wrapper failed")
        add("Elaboración", f"wrapper_{variant['memory_address_bits']}", "Conexión de seis puertos e IRQ en cero", "Configuración de dirección indicada",
            "Yosys", "", "APROBADA", "wrapper/resultados_wrapper.json")

    audit = []
    with ZipFile(result / "auditoria.zip") as archive:
        for variant, failed in (("original", 33), ("actual", 0)):
            checks = list(csv.DictReader(io.StringIO(archive.read(f"{variant}/comprobaciones.csv").decode())))
            require(len(checks) == 68 and sum(c["veredicto"] == "FAIL" for c in checks) == failed, f"Audit {variant}")
            audit.append(dict(variante=variant, escenarios=len({c["escenario"] for c in checks}), controles=len(checks), fallos=failed))
            if variant == "actual":
                for case in checks:
                    add("Auditoría", f"{case['escenario']}/{case['control']}", "Comprobación dirigida del pipeline", "Estímulo del banco histórico",
                        "Simulación", case["ciclo"], "APROBADA", "auditoria.zip#actual/comprobaciones.csv")
    write_csv(result / "auditoria.csv", audit)

    replay = read_csv(result / "reproduccion/reproduccion.csv")
    require(len(replay) == 6 and {r["variante"] for r in replay} == {"actual", *MACHINE_MUTATIONS}, "Incomplete replay inventory")
    with ZipFile(result / "reproduccion/reproduccion.zip") as archive:
        for case in replay:
            baseline = case["variante"] == "actual"
            require(case["veredicto"] == ("PASS" if baseline else "FAIL") and
                    (case["esperado"] == case["observado"]) == baseline, case["variante"])
            folder = f"{case['escenario']}/{case['variante']}"
            require(archive.getinfo(f"{folder}/ondas.wdb").file_size > 0, f"Missing simulation waves: {folder}")
            if not baseline:
                name, before, after = MACHINE_MUTATIONS[case["variante"]]
                source = source_text(rtl_paths[name])
                require(archive.read(f"{folder}/{name}").decode("utf-8") == source.replace(before, after),
                        f"Replay mutation differs: {folder}")
            add("Reproducción en XSim", folder, f"{case['campo']} = {case['observado']}",
                "Memorias reales, caso dirigido", "Simulación", "", "APROBADA" if baseline else "ERROR DETECTADO",
                "reproduccion/reproduccion.csv")

    write_csv(result / "matriz_cierre.csv", rows)
    print(f"Cierre verificado: {len(rows)} filas, {len(reads)} trazas ISA revisadas, {sum(r['relecturas'] for r in reads)} relecturas coherentes.")


if __name__ == "__main__":
    main()

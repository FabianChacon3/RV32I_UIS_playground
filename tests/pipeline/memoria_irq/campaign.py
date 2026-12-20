"""Check memory access faults, trap priority, and machine IRQs on the pipeline."""
import csv
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parent
LINKER = ROOT.parents[1] / "riscv/env/link.ld"
MEMORY = {
    "lw_antes_ecall": (5, 0x10000, True),
    "sw_antes_jal": (7, 0x10004, True),
    "fetch_fuera_imem": (1, 0x10000, True),
    "lw_x0_invalido": (5, 0x10000, True),
    "lw_cruza_fin_ram": (5, 0x10000, True),
    "sw_cruza_fin_ram": (7, 0x10000, False),
    "sw_ram_a_mmio": (7, 0x400, False),
    "sw_mmio_a_ram": (7, 0x800, False),
    "fallo_m_frente_a_irq_y_ecall": (5, 0x10000, True),
    "ultimo_halfword_valido": (None, 0, True),
    "lw_sin_wraparound": (5, 0xffffffff, True),
    "ecall_frente_a_irq": (11, 0, True),
}
INTERRUPTS = {
    "irq_software": (0b001, 0x008, True, (3,), 1),
    "irq_temporizador": (0b010, 0x080, True, (7,), 1),
    "irq_externa": (0b100, 0x800, True, (11,), 1),
    "irq_simultaneas": (0b111, 0x888, True, (11, 3, 7), 1),
    "irq_externa_enmascarada": (0b101, 0x008, True, (3,), 1),
    "irq_mascara_global": (0b111, 0x888, False, (), 1),
    "irq_mascara_individual": (0b111, 0, True, (), 1),
    "irq_al_habilitar_mie": (0b100, 0x800, True, (11,), 1),
    "irq_temporizador_persistente": (0b010, 0x080, True, (7, 7, 7, 7, 7), 5),
}
SIGNALS = ("clk reset pending dut/pcF dut/validE dut/pcE dut/validM dut/pcM dut/validW dut/pcW "
           "dut/faultM dut/exceptionE dut/transferE dut/irqRequestE dut/trapE dut/interruptE "
           "dut/trapW dut/storeEnable dut/aluM dut/csrs/mcause dut/csrs/mepc dut/csrs/mtval")
OBSERVED = ("escenario ciclo tohost traps irqs x10 store_anterior store_joven firma0 firma1 firma2 firma3 "
            "ultima_palabra borde_ram_antes_mmio borde_ram_despues_mmio pines").split()


def build_case(build, toolchain, run, name, program, defines):
    gcc, objcopy, nm = (toolchain / f"riscv64-unknown-elf-{tool}.exe" for tool in ("gcc", "objcopy", "nm"))
    elf, binary = build / f"{name}.elf", build / f"{name}.bin"
    run([gcc, "-march=rv32i_zicsr", "-mabi=ilp32", "-mno-relax", "-nostdlib", "-static",
         "-Wl,--no-relax,--build-id=none", "-T", LINKER, *defines, ROOT / program, "-o", elf],
        build, build / f"{name}_gcc.txt")
    run([objcopy, "-O", "binary", elf, binary], build, build / f"{name}_objcopy.txt")
    image = binary.read_bytes()
    if not 0x8000 < len(image) < 0xf000:
        raise RuntimeError(f"Unexpected memory map for {name}")
    words = struct.iter_unpack("<I", image.ljust(65536, b"\0"))
    (build / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word, in words), encoding="ascii")
    symbols = run([nm, "--defined-only", elf], build, build / f"{name}_nm.txt")
    return {symbol: int(address, 16) for address, _, symbol in (line.split() for line in symbols.splitlines())}


def read_rows(path):
    with path.open(newline="", encoding="ascii") as stream:
        return list(csv.DictReader(stream))


def spike_memory(build, cases, run, parse_trace, image, pin):
    docker = ["docker", "run", "--rm", "--network=none"]
    revision = run([*docker, "--entrypoint", "git", image, "-C", "/src", "rev-parse", "HEAD"],
                   build, build / "spike_revision.txt").strip()
    if revision != pin:
        raise RuntimeError("Unexpected Spike revision")
    run([*docker, "--entrypoint", "git", image, "-C", "/src", "diff", "--exit-code"],
        build, build / "spike_source_check.txt")
    (build / "spike.cmd").write_text("r 1\n" * 96 + "quit\n", encoding="ascii", newline="\n")
    mount = f"type=bind,source={build},target=/programs,readonly"
    result = {}
    for name in cases:
        output = run([*docker, "--mount", mount, image, "--isa=RV32I_zicsr_zicclsm", "--priv=m",
                      "-m0:65536", "--pc=0", "--disable-dtb", "--no-dm", "--log-commits",
                      "-d", "--debug-cmd=/programs/spike.cmd", f"/programs/{name}.elf"],
                     build, build / f"spike_{name}.log")
        stores = {}
        x10 = 0
        for event in parse_trace(output):
            if event["rd"] == 10:
                x10 = event["rd_value"]
            if event["mem_kind"] == 2:
                stores[event["mem_addr"]] = event["mem_value"]
                if event["mem_addr"] == 0xf000:
                    break
        result[name] = dict(tohost=stores.get(0xf000), store_anterior=stores.get(0x8000),
                            store_joven=stores.get(0x8004, 0), x10=x10, firma0=stores.get(0x8010, 0),
                            firma1=stores.get(0x8014, 0), firma2=stores.get(0x8018, 0),
                            firma3=stores.get(0x801c, 0))
    return result


def validate_memory(name, symbols, obs, events, cycles, reference):
    cause, value, _ = MEMORY[name]
    pc = 0x10000 if name == "fetch_fuera_imem" else symbols["fault_pc"]
    x10 = symbols["fault_pc"] + 4 if name == "fetch_fuera_imem" else 0x1122 if cause is None else 77
    expected = dict(tohost=1 if cause is None else 2, store_anterior=45, store_joven=0,
                    x10=x10, firma0=cause or 0, firma1=pc if cause is not None else 0,
                    firma2=value, firma3=x10 if cause is not None else 0)
    failures = [field for field, wanted in expected.items() if int(obs[field], 16) != wanted]
    if any(obs[field] != "11223344" for field in ("ultima_palabra", "borde_ram_antes_mmio", "borde_ram_despues_mmio")):
        failures.append("integridad_ram")
    if name in ("sw_ram_a_mmio", "sw_mmio_a_ram") and int(obs["pines"], 16) != 0x55:
        failures.append("integridad_mmio")
    traps = [(int(event["mcause"], 16), int(event["mepc"], 16), int(event["mtval"], 16)) for event in events]
    if traps != ([] if cause is None else [(cause, pc, value)]) or int(obs["irqs"]) != 0:
        failures.append("trap_preciso")
    simultaneous = {
        "lw_antes_ecall": ("faultM", "exceptionE"),
        "sw_antes_jal": ("faultM", "transferE"),
        "fallo_m_frente_a_irq_y_ecall": ("faultM", "exceptionE", "irqRequestE"),
        "ecall_frente_a_irq": ("exceptionE", "irqRequestE", "trapE"),
    }.get(name)
    if simultaneous and not any(all(row[key] == "1" for key in simultaneous) for row in cycles):
        failures.append("estimulo_simultaneo")
    if reference is not None:
        failures.extend(f"spike_{key}" for key, val in reference.items() if expected[key] != val)
    return failures, (0, 0)


def irq_bits(pending):
    return sum(1 << offset for index, offset in enumerate((3, 7, 11)) if pending & (1 << index))


def validate_irq(name, boundary, obs, events, signatures):
    pending, mask, enabled, causes, _ = INTERRUPTS[name]
    pending_before = irq_bits(pending)
    pending_after = pending_before & ~mask if enabled else pending_before
    status_after = 0x88 if causes else 0x08 if enabled else 0
    expected = dict(tohost=1, store_anterior=45, store_joven=1, x10=1,
                    firma0=pending_before, firma1=mask, firma2=pending_after, firma3=status_after)
    failures = [field for field, wanted in expected.items() if int(obs[field], 16) != wanted]
    wanted = [(0x80000000 | cause, boundary, 0, 0x80) for cause in causes]
    for channel in (events, signatures):
        actual = [(int(e["mcause"], 16), int(e["mepc"], 16), int(e["mtval"], 16),
                   int(e.get("mstatus", e.get("estado")), 16) & 0x88) for e in channel]
        if actual != wanted:
            failures.append("secuencia_irq" if channel is events else "firma_manejador")
    if (int(obs["irqs"]), int(obs["traps"])) != (len(causes), len(causes)):
        failures.append("recuento_irq")
    spacing = [int(b["ciclo"]) - int(a["ciclo"]) for a, b in zip(events, events[1:])]
    return failures, (min(spacing, default=0), max(spacing, default=0))


def audit(build, toolchain, sources, run, simulate, parse_trace, image, pin):
    work = build / "xsim"
    work.mkdir()
    symbols = {}
    lines = [str(len(MEMORY) + len(INTERRUPTS))]
    for number, name in enumerate(MEMORY, 1):
        symbols[name] = build_case(build, toolchain, run, name, "memoria.S", [f"-DCASE_ID={number}"])
        mode = 2 if number == 9 else 3 if number == 12 else 0
        lines.append(f"{name} {symbols[name]['fault_pc']:x} {mode} 4 1")
    for name, (pending, mask, enabled, causes, hold) in INTERRUPTS.items():
        symbols[name] = build_case(build, toolchain, run, name, "interrupciones.S",
                                   [f"-DIRQ_MASK={mask}", f"-DGLOBAL_IRQ={int(enabled)}", f"-DIRQ_COUNT={len(causes)}",
                                    f"-DENABLE_SOURCE_LAST={int(name == 'irq_al_habilitar_mie')}"])
        lines.append(f"{name} {symbols[name]['boundary']:x} 1 {pending:x} {hold}")
    (work / "cases.txt").write_text("\n".join(lines) + "\n", encoding="ascii")
    log = simulate("tb_memoria_irq", sources, ROOT / "tb_memoria_irq.sv", work,
                   sorted((ROOT.parent / "memoria").glob("*.mem")),
                   wave_signals=SIGNALS, wave_duration="50 us")
    observations = [dict(zip(OBSERVED, line.split(",")[1:], strict=True))
                    for line in log.splitlines() if line.startswith("OBS,")]
    if ([row["escenario"] for row in observations] != [*MEMORY, *INTERRUPTS]
            or f"MEM_IRQ_SIM_COMPLETE cases={len(lines)-1}" not in log
            or not (work / "ondas.wdb").stat().st_size):
        raise RuntimeError("Incomplete memory and interrupt campaign")
    references = spike_memory(build, [n for n, (_, _, use_spike) in MEMORY.items() if use_spike],
                              run, parse_trace, image, pin)
    events, signatures, cycles = (read_rows(work / path) for path in ("traps.csv", "firmas_irq.csv", "ciclos.csv"))
    rows = []
    for obs in observations:
        name = obs["escenario"]
        case_events = [row for row in events if row["escenario"] == name]
        if name in MEMORY:
            failures, spacing = validate_memory(name, symbols[name], obs, case_events,
                                                [r for r in cycles if r["escenario"] == name], references.get(name))
        else:
            failures, spacing = validate_irq(name, symbols[name]["boundary"], obs, case_events,
                                             [r for r in signatures if r["escenario"] == name])
        verdict = "FAIL" if failures else "PASS"
        rows.append({**obs, "referencia": "Spike" if name in references else "contrato",
                     "intervalo_min_ciclos": spacing[0], "intervalo_max_ciclos": spacing[1],
                     "veredicto": verdict, "discrepancias": " ".join(failures)})
        print(f"{verdict} {name}" + (f" fields={' '.join(failures)}" if failures else ""), flush=True)
    with (build / "resultados.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    failed = sum(row["veredicto"] == "FAIL" for row in rows)
    print(f"MEM_IRQ_AUDIT_COMPLETE cases={len(rows)} failed={failed} report={build / 'resultados.csv'}")
    return failed

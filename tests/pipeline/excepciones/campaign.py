"""Run short exception programs on both reference and current pipeline RTL."""
import csv
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parent
RV_ENV = ROOT.parents[1] / "riscv/env"
CASES = {
    "ecall_m": 11,
    "ebreak": 3,
    "encoding_cero": 2,
    "mul_sin_m": 2,
    "beq_desalineado": 0,
    "jal_desalineado": 0,
    "jalr_desalineado": 0,
    "bne_no_tomado": None,
    "jalr_impar_alineado": None,
    "ecall_descartado": None,
    "mret_reanuda": 11,
    "mtvec_reenvio_prioridad": 11,
    "mtvec_desde_lw": 11,
    "shift_reservado": 2,
    "jalr_funct3_ilegal": 2,
    "csr_inexistente": 2,
    "operaciones_csr": None,
    "trap_tras_escrituras_csr": 11,
}
ADDRESSES = {
    "store_anterior": 0x8000, "store_joven": 0x8004,
    "mcause": 0x8008, "mepc": 0x800c, "x10": 0x8010, "x11": 0x8014,
    "x12": 0x8018, "mtval": 0x801c, "firma_extra": 0x8020, "estado_retorno": 0x8024,
}
TOHOST = 0xf000
SIGNALS = ("clk reset dut/pcF dut/instrF dut/validD dut/pcD dut/validE dut/pcE dut/instrE "
           "dut/redirect dut/targetE dut/validM dut/pcM dut/storeEnable dut/aluM dut/storeM "
           "dut/validW dut/pcW dut/writeback dut/rdW dut/resultW dut/trapE dut/trapM dut/trapW "
           "dut/exceptionCauseE dut/trapVectorE dut/trapValueW dut/csrs/mepc dut/csrs/mcause")
OBSERVED = ("escenario ciclo ejecuto_E llego_W redirigio destino_E handler_E fetch_X primer_pc_X "
            "tohost store_anterior store_joven mcause mepc x10 x11 x12 mtval firma_extra estado_retorno "
            "traps_E traps_W").split()


def compile_programs(build, toolchain, run):
    symbols = {}
    gcc, objcopy, nm = (toolchain / f"riscv64-unknown-elf-{tool}.exe" for tool in ("gcc", "objcopy", "nm"))
    for number, name in enumerate(CASES, 1):
        elf = build / f"{name}.elf"
        binary = build / f"{name}.bin"
        run([gcc, "-march=rv32i_zicsr", "-mabi=ilp32", "-mno-relax", "-nostdlib", "-static",
             "-Wl,--no-relax,--build-id=none", "-T", RV_ENV / "link.ld", f"-DCASE_ID={number}",
             ROOT / "casos.S", "-o", elf], build, build / f"{name}_gcc.txt")
        run([objcopy, "-O", "binary", elf, binary], build, build / f"{name}_objcopy.txt")
        image = binary.read_bytes()
        if not 0x801f < len(image) <= TOHOST:
            raise RuntimeError(f"Unexpected program map in {elf}")
        words = struct.iter_unpack("<I", image.ljust(65536, b"\0"))
        (build / f"{name}.mem").write_text("".join(f"{word:08x}\n" for word, in words), encoding="ascii")
        addresses = run([nm, "--defined-only", elf], build, build / f"{name}_nm.txt")
        symbols[name] = {symbol: int(address, 16)
                         for address, _, symbol in (line.split() for line in addresses.splitlines())}
    return symbols


def spike_reference(build, names, symbols, run, parse_trace, image, pin):
    docker = ["docker", "run", "--rm", "--network=none"]
    revision = run([*docker, "--entrypoint", "git", image, "-C", "/src", "rev-parse", "HEAD"],
                   build, build / "spike_revision.txt").strip()
    if revision != pin:
        raise RuntimeError("Unexpected Spike reference revision")
    run([*docker, "--entrypoint", "git", image, "-C", "/src", "diff", "--exit-code"],
        build, build / "spike_source_check.txt")
    mount = f"type=bind,source={build},target=/programs,readonly"
    # A trap can end one Spike step batch before its handler runs. Keep stepping
    # across that boundary, with explicit bounds and an independent signature.
    (build / "spike.cmd").write_text("r 1\n" * 72 + "quit\n", encoding="ascii", newline="\n")
    results = {}
    for name in names:
        log = run([*docker, "--mount", mount, image, "--isa=RV32I_zicsr", "--priv=m",
                   "-m0:65536", "--pc=0", "--disable-dtb", "--no-dm", "--log-commits",
                   "-d", "--debug-cmd=/programs/spike.cmd", f"/programs/{name}.elf"],
                  build, build / f"spike_{name}.log")
        events = parse_trace(log)
        board = {address: 0 for address in ADDRESSES.values()}
        for field in ("mcause", "mepc", "mtval"):
            board[ADDRESSES[field]] = 0xffffffff
        for event in events:
            if event["mem_kind"] == 2:
                board[event["mem_addr"]] = event["mem_value"]
            if TOHOST in board:
                break

        cause = CASES[name]
        fault_pc = symbols[name]["fault_pc"]
        handler_pc = symbols[name]["trap_handler"]
        handler = any(event["pc"] == handler_pc for event in events)
        retired_fault = any(event["pc"] == fault_pc for event in events)
        resumes = name == "mret_reanuda"
        runs_younger = resumes or name == "bne_no_tomado"
        wanted = {
            "tohost": 1 if cause is None or resumes else 2, "store_anterior": 45,
            "store_joven": 99 if runs_younger else 0,
            "mcause": 0xffffffff if cause is None else cause,
            "mepc": 0xffffffff if cause is None else fault_pc,
            "x10": fault_pc + 4 if name == "jalr_impar_alineado" else 77,
            "x11": 99 if runs_younger else 0,
            "x12": int(name in ("jalr_impar_alineado", "ecall_descartado")),
            "firma_extra": 0, "estado_retorno": 0,
            "llego_W": int(cause is None), "handler_E": int(cause is not None), "fetch_X": 0,
        }
        if resumes:
            wanted.update(firma_extra=0x80, estado_retorno=0x88)
        elif name == "operaciones_csr":
            wanted.update(x10=0, x11=3, x12=7, firma_extra=5)
        actual = {field: board[address] for field, address in ADDRESSES.items()}
        actual.update(tohost=board.get(TOHOST), llego_W=int(retired_fault), handler_E=int(handler), fetch_X=0)
        if any(actual[field] != value for field, value in wanted.items()):
            raise RuntimeError(f"Reference does not match the test contract in {name}: {actual}; expected {wanted}")
        results[name] = {field: actual[field] for field in wanted}
        results[name]["mtval"] = actual["mtval"]
    return results


def audit(build, toolchain, sources, run, simulate, parse_trace, image, pin):
    symbols = compile_programs(build, toolchain, run)
    work = build / "xsim"
    work.mkdir()
    with (work / "cases.txt").open("w", encoding="ascii") as stream:
        stream.write(f"{len(CASES)}\n")
        for name, addresses in symbols.items():
            stream.write(f"{name} {addresses['fault_pc']:08x} {addresses['trap_handler']:08x}\n")
    memories = sorted((ROOT.parent / "memoria").glob("*.mem"))
    log = simulate("tb_excepciones", sources, ROOT / "tb_excepciones.sv", work, memories,
                   wave_signals=SIGNALS, wave_duration="16 us")
    observed = [dict(zip(OBSERVED, line.split(",")[1:], strict=True))
                for line in log.splitlines() if line.startswith("OBS,")]
    if ([row["escenario"] for row in observed] != list(CASES)
            or f"EXCEPTION_SIM_COMPLETE cases={len(CASES)}" not in log
            or any(row["ejecuto_E"] != "1" for row in observed)
            or not (work / "ondas.wdb").stat().st_size):
        raise RuntimeError(f"Incomplete diagnostic in {work}")
    reference = spike_reference(build, CASES, symbols, run, parse_trace, image, pin)
    rows = []
    for row in observed:
        name = row["escenario"]
        expected = reference[name]
        checks = {field: f"{value:08x}" if field in ADDRESSES or field == "tohost" else str(value)
                  for field, value in expected.items()}
        expected_traps = str(int(CASES[name] is not None))
        checks.update(traps_E=expected_traps, traps_W=expected_traps)
        errors = [field for field, value in checks.items() if row[field] != value]
        verdict = "FAIL" if errors else "PASS"
        rows.append({**row, "pc_caso": f"{symbols[name]['fault_pc']:08x}", "veredicto": verdict,
                     "discrepancias": " ".join(errors),
                     **{f"spike_{key}": value for key, value in checks.items()}})
        print(f"{verdict} {name}" + (f" fields={' '.join(errors)}" if errors else ""), flush=True)
    with (build / "resultados.csv").open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    failed = sum(row["veredicto"] == "FAIL" for row in rows)
    print(f"EXCEPTION_AUDIT_COMPLETE cases={len(rows)} failed={failed} report={build / 'resultados.csv'}")
    return failed

"""Compare architectural retirement CSVs with official Spike commit logs."""
import csv
import re

FIELDS = ("pc", "insn", "next_pc", "rd", "rd_value", "mem_kind",
          "mem_addr", "mem_size", "mem_value")
HEX_FIELDS = {"pc", "insn", "next_pc", "rd_value", "mem_addr", "mem_value"}
COMMIT = re.compile(r"^core\s+0:\s+3\s+0x([0-9a-f]+)\s+\(0x([0-9a-f]+)\)(.*)$")


class Mismatch(ValueError):
    pass


def rtl_trace(path):
    with path.open(newline="", encoding="ascii") as stream:
        reader = csv.DictReader(stream)
        if tuple(reader.fieldnames or ()) != FIELDS:
            raise Mismatch(f"Invalid trace header: {path}")
        rows = [{k: int(v, 16 if k in HEX_FIELDS else 10) for k, v in row.items()}
                for row in reader]
    if not rows:
        raise Mismatch(f"Empty trace: {path}")
    return rows


def spike_trace(text):
    events = []
    for line in text.splitlines():
        match = COMMIT.fullmatch(line)
        if not match:
            # -l also prints disassembly; only privilege-tagged commit records apply.
            if re.match(r"^core\s+\d+:\s+\d\s+0x", line):
                raise Mismatch(f"Unexpected hart, privilege or commit format: {line}")
            continue
        pc, insn, tail = match.groups()
        event = dict.fromkeys(FIELDS, 0)
        event.update(pc=int(pc, 16), insn=int(insn, 16))
        registers = re.findall(r"\bx\s*(\d+)\s+0x([0-9a-f]+)", tail)
        if len(registers) > 1:
            raise Mismatch("Multiple register writes in RV32I commit")
        if registers:
            rd, value = registers[0]
            event.update(rd=int(rd), rd_value=int(value, 16) & 0xffffffff)
        accesses = re.findall(r"\bmem\s+0x([0-9a-f]+)(?:\s+0x([0-9a-f]+))?", tail)
        op = event["insn"] & 0x7f
        if op in (0x03, 0x23):
            if len(accesses) != 1:
                raise Mismatch(f"Expected one RV32 memory access at PC={pc}: {tail}")
            address, value = accesses[0]
            size = 1 << ((event["insn"] >> 12) & 3)
            event.update(mem_kind=1 if op == 0x03 else 2,
                         mem_addr=int(address, 16), mem_size=size)
            if op == 0x23:
                if not value or len(value) != size * 2:
                    raise Mismatch(f"Unexpected store width at PC={pc}: {tail}")
                event["mem_value"] = int(value, 16)
            elif value:
                raise Mismatch(f"Unexpected load log format at PC={pc}: {tail}")
        elif accesses:
            raise Mismatch(f"Unexpected memory access at PC={pc}: {tail}")
        events.append(event)
    for current, following in zip(events, events[1:]):
        current["next_pc"] = following["pc"]
    return events


def compare(actual, reference):
    # Run Spike for exactly N+1 instructions: the final one supplies next_pc.
    if len(reference) != len(actual) + 1:
        raise Mismatch(f"Trace length: RTL={len(actual)}, Spike={len(reference)} (expected RTL+1)")
    terminal = reference[-2]
    if (terminal["mem_kind"], terminal["mem_addr"], terminal["mem_size"], terminal["mem_value"]) != (2, 0xf000, 4, 1):
        raise Mismatch("Spike did not reach the expected PASS store to tohost")
    for index, (dut, golden) in enumerate(zip(actual, reference)):
        for field in FIELDS:
            if dut[field] != golden[field]:
                raise Mismatch(f"instruction={index} pc=0x{golden['pc']:08x} "
                               f"insn=0x{golden['insn']:08x} field={field} "
                               f"RTL=0x{dut[field]:x} Spike=0x{golden[field]:x}")
    return len(actual)

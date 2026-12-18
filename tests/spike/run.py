"""Run the same RV32I ELF on XSim and pinned official Spike, then compare commits."""
import argparse
import copy
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile

from compare import compare, rtl_trace, spike_trace, Mismatch

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[1]
ISA_TESTS = ROOT.parent / "riscv"
RESULTS = ROOT / "Resultados"
PIN = "0d00c02cba00e9cf021ee91ae4d47179021b856c"
IMAGE = "rv32i-spike:0d00c02"


def run(command, **kwargs):
    kwargs.setdefault("timeout", 300)
    return subprocess.run([str(c) for c in command], check=True, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-spike", action="store_true")
    parser.add_argument("--reuse-rtl", action="store_true",
                        help="Compare existing traces only after verifying their provenance")
    args = parser.parse_args()
    RESULTS.mkdir(exist_ok=True)
    (RESULTS / "resumen.json").write_text(json.dumps({"result": "RUNNING"}) + "\n")
    if args.build_spike:
        run(["docker", "build", "-t", IMAGE, ROOT], timeout=1200)
    if not args.reuse_rtl:
        run([sys.executable, ISA_TESTS / "run.py", "--trace"])
    manifest = json.loads((ISA_TESTS / "Resultados/resumen.json").read_text())
    if len(manifest.get("trace_sha256", {})) != 84:
        raise RuntimeError("Missing trace provenance: run tests/riscv/run.py --trace first.")
    for name, digest in manifest["trace_sha256"].items():
        if hashlib.sha256((ISA_TESTS / "Resultados" / name).read_bytes()).hexdigest() != digest:
            raise RuntimeError(f"Trace changed after simulation: {name}")
    for name, digest in manifest["testbench_sha256"].items():
        if hashlib.sha256((ISA_TESTS / name).read_bytes()).hexdigest() != digest:
            raise RuntimeError(f"Testbench changed after simulation: {name}")
    for name, digest in manifest["rtl_sha256"].items():
        if hashlib.sha256((REPO / "core/monociclo" / name).read_bytes()).hexdigest() != digest:
            raise RuntimeError(f"RTL changed after trace collection: {name}")
    source_commit = subprocess.check_output(
        ["docker", "run", "--rm", "--network=none", "--entrypoint", "git", IMAGE,
         "-C", "/src", "rev-parse", "HEAD"], text=True).strip()
    if source_commit != PIN:
        raise RuntimeError(f"Wrong Spike source revision in image: {source_commit}")
    run(["docker", "run", "--rm", "--network=none", "--entrypoint", "git", IMAGE,
         "-C", "/src", "diff", "--exit-code"])
    mount = f"type=bind,source={ISA_TESTS / 'build'},target=/programs,readonly"
    records = []
    reference_logs = []
    commands = {}
    failure = None
    for name in manifest["tests"]:
        actual = {top: rtl_trace(ISA_TESTS / f"Resultados/{top}_{name}.csv")
                  for top in ("core", "loader")}
        elf = ISA_TESTS / f"build/{name}.elf"
        if hashlib.sha256(elf.read_bytes()).hexdigest() != manifest["elf_sha256"][name]:
            raise RuntimeError(f"ELF changed after compilation: {name}")
        if len(actual["core"]) != len(actual["loader"]):
            raise Mismatch(f"RTL tops retired different counts: {name}")
        command = ["docker", "run", "--rm", "--network=none", "--mount", mount, IMAGE,
                   "--isa=RV32I_zicclsm", "--priv=m", "-m0:65536", "--pc=0",
                   "--disable-dtb", "--no-dm", "--log-commits", f"--instructions={len(actual['core'])+1}",
                   f"/programs/{name}.elf"]
        commands[name] = command
        logpath = RESULTS / f"spike_{name}.log"
        with logpath.open("w", encoding="utf-8") as stream:
            run(command, stdout=stream, stderr=subprocess.STDOUT)
        reference = spike_trace(logpath.read_text())
        reference_logs.append((name, actual["core"], reference))
        try:
            for top, trace in actual.items():
                count = compare(trace, reference)
                records.append({"test": name, "top": top, "instructions": count, "result": "PASS"})
        except Mismatch as error:
            failure = {"test": name, "reason": str(error), "command": command}
            (RESULTS / "primera_discrepancia.json").write_text(json.dumps(failure, indent=2))
            raise
        print(f"DIFF_PASS {name} instructions={len(actual['core'])} tops=2", flush=True)
    # Negative controls use the actual reference logs; no new DUT or ISS implementation.
    mutations = {}
    for field in ("pc", "insn", "next_pc", "rd", "rd_value", "mem_kind", "mem_addr", "mem_size", "mem_value"):
        for name, trace, reference in reference_logs:
            candidates = [i for i, event in enumerate(trace)
                          if (field not in ("mem_addr", "mem_size", "mem_value") or event["mem_kind"] == 2)
                          and (field not in ("rd", "rd_value") or event["rd"] != 0)]
            if candidates:
                changed = copy.deepcopy(trace)
                changed[candidates[0]][field] ^= 1
                try:
                    compare(changed, reference)
                except Mismatch:
                    mutations[field] = "DETECTED"
                else:
                    raise RuntimeError(f"Comparator missed mutation of {field}")
                break
        if field not in mutations:
            raise RuntimeError(f"No fixture for mutation: {field}")
    try:
        compare(reference_logs[0][1][:-1], reference_logs[0][2])
    except Mismatch:
        mutations["missing_instruction"] = "DETECTED"
    else:
        raise RuntimeError("Comparator missed truncated trace")
    with (RESULTS / "resultados.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=["test", "top", "instructions", "result"])
        writer.writeheader()
        writer.writerows(records)
    identity = subprocess.check_output(["docker", "image", "inspect", IMAGE, "--format", "{{.Id}}"], text=True).strip()
    summary = {"spike_upstream": "https://github.com/riscv-software-src/riscv-isa-sim",
               "spike_commit": PIN, "docker_image": identity,
               "isa": "RV32I_zicclsm", "memory": "0:65536", "entry": 0,
               "tests": len(manifest["tests"]), "comparisons": len(records),
               "instructions_compared": sum(row["instructions"] for row in records),
               "fields": list(reference_logs[0][1][0]), "negative_controls": mutations,
               "rtl_sha256": manifest["rtl_sha256"], "elf_sha256": manifest["elf_sha256"],
               "testbench_sha256": manifest["testbench_sha256"],
               "trace_sha256": manifest["trace_sha256"],
               "spike_log_sha256": {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                                    for p in RESULTS.glob("spike_*.log")},
               "commands": commands,
               "result": "PASS"}
    (RESULTS / "resumen.json").write_text(json.dumps(summary, indent=2) + "\n")
    with zipfile.ZipFile(RESULTS / "evidencias.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name in manifest["trace_sha256"]:
            archive.write(ISA_TESTS / "Resultados" / name, arcname="rtl/" + name)
        for name in manifest["tests"]:
            path = RESULTS / f"spike_{name}.log"
            archive.write(path, arcname="spike/" + path.name)
    print(f"DIFFERENTIAL_PASS tests={summary['tests']} comparisons={len(records)} "
          f"instructions={summary['instructions_compared']} negative_controls={len(mutations)}")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        RESULTS.mkdir(exist_ok=True)
        (RESULTS / "resumen.json").write_text(json.dumps({"result": "FAIL", "reason": str(error)}, indent=2) + "\n")
        raise

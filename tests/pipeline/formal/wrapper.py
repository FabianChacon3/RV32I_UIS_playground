"""Check the six-port wrapper by elaborating its connections in Yosys."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
from uuid import uuid4

from run import IMAGE, REPO, ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    build = ROOT.parent / "build" / ("wrapper_" + uuid4().hex[:12])
    build.mkdir(parents=True)
    print(f"Run directory: {build}", flush=True)
    shutil.copyfile(REPO / "core/pipeline/RV32I_Pipe.v", build / "RV32I_Pipe.v")
    script = "\n".join([
        "read_verilog RV32I_Pipe.v",
        "delete RV32I_Pipe_IRQ",
        "write_json wrapper_default.json",
        "chparam -set MEM_ADDR_BITS 12 RV32I_Pipe",
        "write_json wrapper_12.json",
        "chparam -set MEM_ADDR_BITS 16 -set SYNC_MEM 1 RV32I_Pipe",
        "write_json wrapper_sync_16.json",
        "chparam -set MEM_ADDR_BITS 12 -set SYNC_MEM 1 RV32I_Pipe",
        "write_json wrapper_sync_12.json",
    ])
    (build / "wrapper.ys").write_text(script + "\n", newline="\n")
    subprocess.run(["docker", "run", "--rm", "--network=none", "--entrypoint", "bash",
                    "--mount", f"type=bind,source={build},target=/out", "-w", "/out",
                    IMAGE, "-lc", "yosys -Q -T -l wrapper.log -s wrapper.ys"], check=True)

    rows = []
    for suffix, bits, sync in (("default", 16, 0), ("12", 12, 0), ("sync_16", 16, 1), ("sync_12", 12, 1)):
        design = json.loads((build / f"wrapper_{suffix}.json").read_bytes())
        wrapper = design["modules"]["RV32I_Pipe"]
        ports = wrapper["ports"]
        expected_ports = {"clk", "WE_mem", "WD_mem", "Reset", "INPUTSP1", "READINGP1"}
        assert set(ports) == expected_ports
        assert len(wrapper["cells"]) == 1
        core = next(iter(wrapper["cells"].values()))
        assert core["type"] == "RV32I_Pipe_IRQ"
        assert int(core["parameters"]["MEM_ADDR_BITS"], 2) == bits
        assert int(core["parameters"]["SYNC_MEM"], 2) == sync
        assert int(core["parameters"]["BRANCH_FAST"], 2) == 2
        assert int(core["parameters"]["FAST_IMEM"], 2) == 1
        assert int(core["parameters"]["FAST_DMEM"], 2) == 1
        expected_connections = {name: ports[name]["bits"] for name in expected_ports}
        expected_connections.update(irqSoftware=["0"], irqTimer=["0"], irqExternal=["0"])
        assert core["connections"] == expected_connections
        rows.append(dict(memory_address_bits=bits, sync_memory=sync, branch_fast=2, fast_imem=1, fast_dmem=1, status="PASS"))
    (build / "resultados_wrapper.json").write_text(json.dumps(rows, indent=2) + "\n")
    if args.output:
        args.output.mkdir(parents=True, exist_ok=True)
        for name in ("resultados_wrapper.json", "wrapper.ys", "wrapper.log",
                     "wrapper_default.json", "wrapper_12.json", "wrapper_sync_16.json", "wrapper_sync_12.json"):
            shutil.copyfile(build / name, args.output / name)
    print("PASS: the six-port wrapper connects one core with all IRQ inputs low.")


if __name__ == "__main__":
    main()

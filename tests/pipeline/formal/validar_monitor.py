"""Validate the passive RVFI fields through the existing simulation entry point."""
import importlib.util
from pathlib import Path
import sys
from uuid import uuid4
import shutil
from run import ROOT, REPO
sys.modules.pop("run", None)

build = ROOT.parent / "build" / ("monitor_" + uuid4().hex[:12])
build.mkdir(parents=True)
sys.path.insert(0, str(ROOT.parent))
spec = importlib.util.spec_from_file_location("pipeline_regression", ROOT.parent / "run.py")
regression = importlib.util.module_from_spec(spec)
spec.loader.exec_module(regression)

fields = {"valid":1,"order":64,"insn":32,"trap":1,"halt":1,"intr":1,"mode":2,"ixl":2,
          "rs1_addr":5,"rs2_addr":5,"rs1_rdata":32,"rs2_rdata":32,"rd_addr":5,"rd_wdata":32,
          "pc_rdata":32,"pc_wdata":32,"mem_addr":32,"mem_rmask":4,"mem_wmask":4,"mem_rdata":32,"mem_wdata":32}
ports = ", ".join(f"output [{width-1}:0] rvfi_{name}" for name,width in fields.items())
source = (REPO / "core/pipeline/RV32I_Pipe.v").read_text()
source = source.replace("output reg [6:0] READINGP1", "output reg [6:0] READINGP1, " + ports, 1)
source = source.replace("endmodule", (ROOT / "rvfi_monitor.svh").read_text() + "\nendmodule", 1)
instrumented = build / "RV32I_Pipe.v"
instrumented.write_text(source)
sources = [instrumented if p.name == "RV32I_Pipe.v" else p for p in regression.active_sources()]
regression.active_sources = lambda: sources
bench = (ROOT.parent / "tb_pipeline.sv").read_text()
bench = bench.replace("dut(clk, loading, word_in, reset, 4'ha, 1'b0, 1'b0, 1'b0, pins);",
    "dut(.clk(clk), .WE_mem(loading), .WD_mem(word_in), .Reset(reset), .INPUTSP1(4'ha), "
    ".irqSoftware(1'b0), .irqTimer(1'b0), .irqExternal(1'b0), .READINGP1(pins));")
bench = bench.replace("pc = dut.pcW; instr = dut.instrW; next_pc = dut.nextPcW;", """
                    pc = dut.pcW; instr = dut.instrW; next_pc = dut.nextPcW;
                    if (dut.rvfi_valid !== 1 || dut.rvfi_trap !== 0 || dut.rvfi_order !== retired ||
                        dut.rvfi_pc_rdata !== pc || dut.rvfi_pc_wdata !== next_pc || dut.rvfi_insn !== instr)
                        $fatal(1, "RVFI metadata mismatch");
                    if (uses_rs1(instr[6:0]) && dut.rvfi_rs1_rdata !== dut.regs.r[instr[19:15]])
                        $fatal(1, "RVFI rs1 mismatch");
                    if (uses_rs2(instr[6:0]) && dut.rvfi_rs2_rdata !== dut.regs.r[instr[24:20]])
                        $fatal(1, "RVFI rs2 mismatch");
                    if (dut.rvfi_rd_addr !== (dut.writeback ? dut.rdW : 5'b0) ||
                        dut.rvfi_rd_wdata !== (dut.writeback ? dut.resultW : 32'b0))
                        $fatal(1, "RVFI writeback mismatch");
                    if (dut.memWriteW && ((dut.rvfi_mem_wdata & ((64'd1 << (8*(1 << instr[13:12]))) - 1)) !== store_bytesW))
                        $fatal(1, "RVFI memory write mismatch");
""")
benchpath = build / "tb_pipeline.sv"
benchpath.write_text(bench)
simulate = regression.simulate

def monitored(top, inputs, bench, *args, **kwargs):
    if Path(bench).name == "tb_pipeline.sv":
        bench = benchpath
    return simulate(top, inputs, bench, *args, **kwargs)

regression.simulate = monitored
sys.argv = [str(ROOT.parent / "run.py"), "--ibex", "--negative-checks"]
before_runs = set(regression.BUILD.glob("pipeline_*"))
regression.main()
created = set(regression.BUILD.glob("pipeline_*")) - before_runs
assert len(created) == 1
result = created.pop()
target = ROOT / "Resultados"
target.mkdir(exist_ok=True)
shutil.copyfile(result / "resumen.json", target / "monitor_simulacion.json")
shutil.copyfile(result / "xsim/simulate.txt", target / "monitor_xsim.txt")

"""Validate the passive RVFI fields through the existing simulation entry point."""
import argparse
import importlib.util
from pathlib import Path
import sys
from uuid import uuid4
import shutil
from run import ROOT, REPO, RVFI_WIDTHS
sys.modules.pop("run", None)

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--output", type=Path, default=ROOT / "Resultados")
campaign = parser.add_mutually_exclusive_group()
campaign.add_argument("--memory-irq", action="store_true", help="Check RVFI during directed traps and interrupts")
campaign.add_argument("--exceptions", action="store_true", help="Check RVFI during directed exception programs")
args = parser.parse_args()
build = ROOT.parent / "build" / ("monitor_" + uuid4().hex[:12])
build.mkdir(parents=True)
sys.path.insert(0, str(ROOT.parent))
spec = importlib.util.spec_from_file_location("pipeline_regression", ROOT.parent / "run.py")
regression = importlib.util.module_from_spec(spec)
spec.loader.exec_module(regression)

ports = ", ".join(f"output [{width-1}:0] rvfi_{name}" for name, width in RVFI_WIDTHS.items())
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
if args.memory_irq or args.exceptions:
    directed = ROOT.parent / ("memoria_irq/tb_memoria_irq.sv" if args.memory_irq else "excepciones/tb_excepciones.sv")
    case_name = "name" if args.memory_irq else "scenario"
    bench = directed.read_text()
    bench = bench.replace("dut(clk, 1'b0, 32'b0, reset, 4'b0, 1'b0, 1'b0, 1'b0, pins);",
        "dut(.clk(clk), .WE_mem(1'b0), .WD_mem(32'b0), .Reset(reset), .INPUTSP1(4'b0), "
        ".irqSoftware(1'b0), .irqTimer(1'b0), .irqExternal(1'b0), .READINGP1(pins));")
    bench = bench.replace("    initial begin\n", """    reg rvfiHandlerPending;
    reg [31:0] rvfiVector, rvfiHandlerPc;
    reg [63:0] expectedOrder;
    wire rvfiExpectedTrap = dut.trapW && !dut.interruptW;

    initial begin
""", 1)
    bench = bench.replace("            cycle = 0;", """            rvfiHandlerPending = 0;
            rvfiVector = 0;
            rvfiHandlerPc = 0;
            expectedOrder = 0;
            cycle = 0;""", 1)
    bench = bench.replace("                #1;", f"""                if (dut.rvfi_valid !== (dut.validW || rvfiExpectedTrap) ||
                    dut.rvfi_order !== expectedOrder)
                    $fatal(1, "RVFI event or order mismatch in %s", {case_name});
                if (dut.rvfi_valid) begin
                    if (dut.rvfi_pc_rdata !== dut.pcW || dut.rvfi_trap !== rvfiExpectedTrap ||
                        dut.rvfi_intr !== rvfiHandlerPending)
                        $fatal(1, "RVFI trap or handler marker mismatch in %s", {case_name});
                    if (rvfiHandlerPending && dut.rvfi_pc_rdata !== rvfiHandlerPc)
                        $fatal(1, "RVFI first handler PC mismatch in %s", {case_name});
                    expectedOrder++;
                    rvfiHandlerPending = 0;
                end
                if (dut.trapW) begin
                    if (rvfiExpectedTrap && (dut.rvfi_pc_wdata !== rvfiVector ||
                        dut.rvfi_rd_addr !== 0 || dut.rvfi_mem_rmask !== 0 || dut.rvfi_mem_wmask !== 0))
                        $fatal(1, "RVFI exception effects or target mismatch in %s", {case_name});
                    if (rvfiExpectedTrap && dut.trapCauseW == 1 && dut.rvfi_insn !== 0)
                        $fatal(1, "RVFI faulting fetch supplied instruction bits in %s", {case_name});
                    if (rvfiExpectedTrap && (dut.trapCauseW == 1 || dut.trapCauseW == 2) &&
                        (dut.rvfi_rs1_addr !== 0 || dut.rvfi_rs2_addr !== 0 ||
                         dut.rvfi_rs1_rdata !== 0 || dut.rvfi_rs2_rdata !== 0))
                        $fatal(1, "RVFI reported operands for an illegal or unavailable instruction in %s", {case_name});
                    rvfiHandlerPc = rvfiVector;
                    rvfiHandlerPending = 1;
                end
                if (dut.faultM || dut.trapE) rvfiVector = dut.trapVectorE;
                #1;""", 1)
    benchpath = build / directed.name
    benchpath.write_text(bench)
simulate = regression.simulate

def monitored(top, inputs, bench, *args, **kwargs):
    if Path(bench).name == benchpath.name:
        bench = benchpath
    return simulate(top, inputs, bench, *args, **kwargs)

regression.simulate = monitored
sys.argv = [str(ROOT.parent / "run.py")]
if args.memory_irq:
    sys.argv.append("--audit-memory-irq")
elif args.exceptions:
    sys.argv.append("--audit-exceptions")
else:
    sys.argv.extend(("--ibex", "--negative-checks"))
run_id = uuid4()
regression.uuid4 = lambda: run_id
try:
    regression.main()
except SystemExit as failure:
    if failure.code:
        raise
result = regression.BUILD / f"pipeline_{run_id.hex[:12]}"
target = args.output
target.mkdir(parents=True, exist_ok=True)
if args.memory_irq or args.exceptions:
    label = "memoria_irq" if args.memory_irq else "excepciones"
    shutil.copyfile(result / "resultados.csv", target / f"monitor_{label}.csv")
    shutil.copyfile(result / "xsim/simulate.txt", target / f"monitor_{label}_xsim.txt")
else:
    shutil.copyfile(result / "resumen.json", target / "monitor_simulacion.json")
    shutil.copyfile(result / "xsim/simulate.txt", target / "monitor_xsim.txt")

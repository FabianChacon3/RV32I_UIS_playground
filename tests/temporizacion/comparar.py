"""Consolidate the routed results of the three timing interventions."""
import csv
import hashlib
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "Resultados"
BASE = ROOT.parent / "optimizacion/Resultados/pipeline_bram"
CONFIG = [("Base", BASE), ("Comparación ALU", RESULTS / "comparacion_alu"),
          ("Comparador directo", RESULTS / "comparador_directo"),
          ("Directo + IMEM", RESULTS / "imem"),
          ("Directo + IMEM + DMEM", RESULTS / "dmem")]


def resource(report, name):
    match = re.search(rf"^\|\s*{name}\*?\s*\|\s*([\d,]+)\s*\|", report, re.M)
    if not match:
        raise ValueError(f"Missing resource {name}")
    return int(match[1].replace(",", ""))


def read(name, directory):
    manifest = json.loads((directory / "resumen.json").read_text())
    path = directory / "informes.zip"
    if manifest["result"] != "PASS" or hashlib.sha256(path.read_bytes()).hexdigest() != manifest["archive_sha256"]:
        raise RuntimeError(f"Incomplete Vivado evidence: {name}")
    with zipfile.ZipFile(path) as archive:
        timing = list(csv.DictReader(archive.read("timing.csv").decode().splitlines()))
        internal = next(row for row in timing if row["category"] == "registers")
        summary = archive.read("timing_route.rpt").decode().split("Design Timing Summary")[1].split("Clock Summary")[0]
        match = re.search(r"^\s*(-?[\d.]+)\s+(-?[\d.]+)\s+(\d+)\s+\d+\s+(-?[\d.]+)\s+-?[\d.]+\s+(\d+)", summary, re.M)
        if not match:
            raise RuntimeError("Missing timing summary")
        wns, tns, setup_fail, whs, hold_fail = match.groups()
        utilization = archive.read("utilization_route.rpt").decode()
        levels = re.search(r"Logic Levels:\s*(\d+)", archive.read("reg_to_reg.rpt").decode())
        assert levels
        fmax = 1000/(float(internal["requirement_ns"])-float(internal["slack_ns"]))
        return dict(configuracion=name, branch_fast=manifest.get("branch_fast",0),
                    fast_imem=int(manifest.get("fast_imem",False)), fast_dmem=int(manifest.get("fast_dmem",False)),
                    lut=resource(utilization,"Slice LUTs"), ff=resource(utilization,"Slice Registers"),
                    bram=resource(utilization,"Block RAM Tile"), wns_ns=float(wns), tns_ns=float(tns),
                    endpoints_setup=int(setup_fail), whs_ns=float(whs), endpoints_hold=int(hold_fail),
                    niveles=int(levels[1]), frecuencia_mhz=round(fmax,3),
                    mips=round(fmax*22057/26932,3), origen=internal["start"], destino=internal["end"])


def plot(rows):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    labels = [r["configuracion"] for r in rows]
    palette = ["#9ca9b6"]+["#365b7d"]*(len(rows)-2)+["#18816b"]
    fig, panels = plt.subplots(1,3,figsize=(12.6,4.5),sharey=True,
                               gridspec_kw={"width_ratios":[1,1,1]})
    for ax,key,title,fmt in zip(panels,("lut","frecuencia_mhz","wns_ns"),
                                ("Área (LUT)","Frecuencia estimada (MHz)","Margen de setup (ns)"),
                                ("d",".2f","+.3f")):
        values=[r[key] for r in rows]
        ax.barh(labels,values,color=palette,height=.55)
        ax.set_title(title,fontweight="semibold",pad=14)
        low=min(0,min(values)); high=max(values)
        span=max(1,high-low)
        ax.set_xlim(low-span*.18 if key == "wns_ns" else 0, high+span*.28)
        for i,value in enumerate(values):
            position = high+span*.04 if key=="frecuencia_mhz" else (
                value+span*.03 if value>=0 else value-span*.03)
            ax.text(position,i,format(value,fmt),va="center",
                    ha="left" if value>=0 else "right",fontsize=10)
        ax.tick_params(axis="y",length=0)
        if key=="frecuencia_mhz":
            ax.axvline(1000/15,color="#b36329",linestyle="--",linewidth=1.5)
        if key=="wns_ns":
            ax.axvline(0,color="#343c43",linewidth=1)
        ax.grid(axis="x",alpha=.18)
        ax.set_axisbelow(True)
        ax.spines[["top","right","left"]].set_visible(False)
    panels[0].invert_yaxis()
    fig.suptitle("Optimización de temporización del pipeline RV32I",fontsize=15,fontweight="bold",y=1.02)
    fig.text(.52,.015,"Vivado 2024.2 · XC7A35T · 64 KiB por memoria · objetivo 15 ns",ha="center",fontsize=10)
    fig.tight_layout(rect=[0,.055,1,1])
    fig.savefig(RESULTS/"comparacion_optimizaciones.png",dpi=190,bbox_inches="tight",facecolor="white")
    plt.close(fig)


def main():
    rows=[read(name,path) for name,path in CONFIG]
    with (RESULTS/"comparacion_optimizaciones.csv").open("w",newline="",encoding="utf-8") as stream:
        writer=csv.DictWriter(stream,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    plot(rows)


if __name__=="__main__":
    main()

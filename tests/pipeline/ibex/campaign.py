"""Run the Ibex reference alongside the existing Spike and XSim campaign."""
import csv
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parent
IMAGE = "hpretl/iic-osic-tools@sha256:b87b3f1af9ba72d9486466ea777cf4248e96e20d9dba76d67259bc185db3859c"
UPSTREAM = {
    "ibex": ("38c070939183cc10940b66c8e9e04eeca6b65470", "src"),
    "fusesoc": ("14dfc825ced58fe1fb343662fa80fc4fbd0fdc50", "fusesoc"),
    "edalize": ("5ae2c3e1ca306e27d81ce5fcc769f62cb7ac42d0", "edalize"),
}
BENCHMARKS = {
    "micro_alu_independent": 1,
    "micro_alu_raw": 2,
    "micro_load_independent": 3,
    "micro_load_use": 4,
    "micro_branch_not_taken": 5,
    "micro_branch_taken": 6,
    "micro_jalr_raw": 7,
}
CORES = ("uis", "ibex2", "ibex3")
CYCLE_COUNTERS = ("cycle", "load_hazard", "memory_wait", "branch_wait", "redirects")


def local_git(source):
    return ["git", "-c", f"safe.directory={source.as_posix()}", "-C", source]


def setup(reference, image, output, run):
    reference.mkdir(parents=True, exist_ok=True)
    for name, (revision, folder) in UPSTREAM.items():
        source = reference / folder
        if source.exists():
            if run([*local_git(source), "rev-parse", "HEAD"], output,
                   output / f"{name}_setup.txt").strip() != revision:
                raise RuntimeError(f"Existing reference at {source} differs from the required version")
            continue
        with TemporaryDirectory(dir=reference) as temp:
            staging = Path(temp) / folder
            run(["git", "init", staging], output, output / f"{name}_init.txt")
            run([*local_git(staging), "fetch", "--depth", "1", f"https://github.com/lowRISC/{name}.git", revision],
                output, output / f"{name}_fetch.txt")
            run([*local_git(staging), "checkout", "--detach", revision], output, output / f"{name}_checkout.txt")
            staging.rename(source)
    try:
        run(["docker", "image", "inspect", image, "--format", "{{.Id}}"], output,
            output / "ibex_container.txt")
    except RuntimeError:
        run(["docker", "pull", image], output, output / "ibex_pull.txt", timeout=600)


def simulate_ibex(build, source, tools, image, names, run):
    for name, (revision, folder) in UPSTREAM.items():
        checkout = source if name == "ibex" else tools / folder
        git = local_git(checkout)
        if run([*git, "rev-parse", "HEAD"], build, build / f"{name}_revision.txt").strip() != revision:
            raise RuntimeError(f"Unrecognized {name} reference at {checkout}")
        run([*git, "diff", "--exit-code", "HEAD"], build, build / f"{name}_source_check.txt")
        run([*git, "archive", "--format=tar", f"--output={build / f'{name}_source.tar'}", "HEAD"],
            build, build / f"{name}_archive.txt")
    image_id = run(["docker", "image", "inspect", image, "--format", "{{.Id}}"],
                   build, build / "ibex_image.txt").strip()
    work = build / "ibex"
    work.mkdir()
    for name in names:
        (work / name).mkdir()
    (work / "programs.txt").write_text("\n".join(names) + "\n", encoding="ascii", newline="\n")
    run(["docker", "run", "--rm", "--network=none", "--entrypoint", "bash",
         "--mount", f"type=bind,source={ROOT},target=/bench,readonly",
         "--mount", f"type=bind,source={build},target=/out",
         image_id, "-lc", "bash /bench/simulate.sh"], build, build / "ibex_build_and_run.log", timeout=480)


def measurements(build, name, traces, nm, run):
    symbols = run([nm, "--defined-only", build / f"{name}.elf"], build, build / f"{name}_nm.txt")
    addresses = dict((label, int(address, 16)) for address, label in
                     re.findall(r"^([0-9a-f]+) \w measure_(begin|end)$", symbols, re.M))
    if addresses.keys() != {"begin", "end"}:
        raise RuntimeError(f"Missing measurement labels: {name}")
    begin, end = addresses["begin"], addresses["end"]
    retired = [event["pc"] for event in traces["uis"]]
    if retired.count(begin) != 1 or retired.count(end) != 1:
        raise RuntimeError(f"Measurement labels must each retire once: {name}")
    first, last = retired.index(begin), retired.index(end)
    if first >= last:
        raise RuntimeError(f"Invalid measurement interval: {name}")

    rows = []
    for core in CORES:
        path = (build / "xsim" / f"{name}_cycles.csv" if core == "uis"
                else build / "ibex" / name / f"{core}_cycles.csv")
        with path.open(newline="", encoding="ascii") as stream:
            cycles = list(csv.DictReader(stream))
        if len(cycles) != len(retired):
            raise RuntimeError(f"Retire/timing trace length differs: {path}")
        interval = {key: int(cycles[last][key]) - int(cycles[first][key])
                    for key in CYCLE_COUNTERS if key in cycles[first]}
        if interval["cycle"] < last - first or min(interval.values()) < 0:
            raise RuntimeError(f"Invalid cycle or event accounting: {path}")
        rows.append(dict(program=name, core=core, retired=last - first, cycles=interval["cycle"],
                         cpi=round(interval["cycle"] / (last - first), 6),
                         load_hazard=interval["load_hazard"], memory_wait=interval.get("memory_wait"),
                         branch_wait=interval.get("branch_wait"), redirects=interval.get("redirects")))
    return rows


def write_evidence(build, report, micro, names, sha):
    for filename, rows in (("resultados_ibex.csv", report), ("microarquitectura.csv", micro)):
        with (build / filename).open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
    with zipfile.ZipFile(build / "evidencias_ibex.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        for name in names:
            for core in CORES[1:]:
                archive.write(build / "ibex" / name / f"{core}.csv", f"{name}/{core}.csv")
        for name in BENCHMARKS:
            archive.write(build / f"{name}.elf", f"{name}/programa.elf")
            archive.write(build / f"spike_{name}.log", f"{name}/spike.log")
            for suffix in (".csv", "_cycles.csv"):
                archive.write(build / "xsim" / f"{name}{suffix}", f"{name}/uis{suffix}")
            for core in CORES[1:]:
                archive.write(build / "ibex" / name / f"{core}_cycles.csv", f"{name}/{core}_cycles.csv")
    log = (build / "ibex_build_and_run.log").read_text(encoding="utf-8", errors="replace")
    summary = {
        "programs": len(report), "architectural_instructions_per_core": sum(row["retired"] for row in report),
        "source_revisions": {name: revision for name, (revision, _) in UPSTREAM.items()},
        "eda_image": (build / "ibex_image.txt").read_text().strip(),
        "verilator": next(line for line in log.splitlines() if line.startswith("Verilator ")),
        "ibex_config": {"BranchTargetALU": 1, "WritebackStage": [0, 1], "RV32M": "None"},
        "program_sha256": {name: sha((build / f"{name}.elf").read_bytes()) for name in names},
        "evidence_sha256": sha((build / "evidencias_ibex.zip").read_bytes()),
    }
    (build / "resumen_ibex.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

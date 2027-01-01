"""Prepare isolated, pinned Bender inputs for the RV64 SoC simulation."""

import concurrent.futures
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "runs/v80"
LOCK = Path(__file__).with_name("rtl.lock")


def checkout(pin):
    name, commit, url = pin
    dest = BUILD / "ips" / f"{name}-{commit}"
    if not dest.exists():
        # Prefer sibling repositories as object sources, never as mutable inputs.
        sibling = ROOT.parent / Path(url).stem
        local = (sibling / ".git").exists() and subprocess.run(
            ["git", "-C", sibling, "cat-file", "-e", commit + "^{commit}"],
            stderr=subprocess.DEVNULL,
        ).returncode == 0
        with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
            subprocess.run(["git", "init", "-q", tmp], check=True)
            subprocess.run(["git", "-C", tmp, "fetch", "-q", "--no-tags",
                            "--depth=1", str(sibling) if local else url, commit], check=True)
            subprocess.run(["git", "-C", tmp, "checkout", "-q", "--detach", commit],
                           check=True)
            Path(tmp).rename(dest)

    def git(*args):
        return subprocess.check_output(["git", "-C", dest, *args], text=True).strip()

    if (git("rev-parse", "HEAD") != commit or
            git("status", "--porcelain", "--untracked-files=all", "--ignored")):
        raise SystemExit(f"Unexpected revision or files in {dest}; move it aside and retry")
    return name, dest


def stage_manifest(source, stage):
    # Bender omits packages when dependency keys differ from package names.
    manifest = (source / "Bender.yml").read_text()
    for alias, name in (("ariane", "cva6"), ("cv_x_if", "core_v_xif"), ("poly_mem", "polymem")):
        manifest = re.sub(rf"(?m)^([ \t]*){alias}:", rf"\g<1>{name}:", manifest)
    stage.mkdir(exist_ok=True)
    (stage / "Bender.yml").write_text(manifest)
    (stage / "src").mkdir()
    for folder in (source / "src").iterdir():
        if folder.is_dir() and folder.name != "ips":
            (stage / "src" / folder.name).symlink_to(folder)


def simulation_ram(source, stage):
    # Two clocked ports write one array. SystemVerilog forbids a second
    # writer for always_ff. Keep both edges and nonblocking assignments.
    code = source.read_text()
    edge = "always_ff @(posedge clk)"
    if code.count(edge) != 2 or source.parent.name != "memory_templates":
        raise SystemExit(f"Review the simulation RAM adapter for {source}")
    model = stage / source.name
    model.write_text(code.replace(edge, "always @(posedge clk)"))
    dest = BUILD / source.name
    model.replace(dest)
    return dest


def checked_path(source, roots):
    path = source.resolve(strict=True)
    if path.is_relative_to(ROOT / "src/ips") or not any(path.is_relative_to(root) for root in roots):
        raise SystemExit(f"Unexpected Bender input: {path}")
    return path


def generate(bender, paths, stage):
    stage_manifest(ROOT, stage)
    accelerator = stage / "matrix_accelerator"
    stage_manifest(paths["matrix_accelerator"], accelerator)
    overrides = {name: {"path": str(path)} for name, path in paths.items()}
    overrides["matrix_accelerator"]["path"] = str(accelerator)
    (stage / "Bender.local").write_text(json.dumps({"overrides": overrides}))
    targets = ["rtl", "simulation", "sim_demo", "cv32a6_imac_sv0",
               "exclude_first_pass_decoder", "tech_cells_generic_include_tc_clk",
               "tech_cells_generic_include_tc_sram"]
    cmd = [bender, "--local"]
    subprocess.run([*cmd, "update"], cwd=stage, check=True)
    listing = subprocess.check_output(
        [*cmd, "script", "-D", "PRF_DOUBLE_FREQ", "-D", "COMMON_CELLS_ASSERTS_OFF",
         *[arg for t in targets for arg in ("-t", t)], "flist-plus"],
        cwd=stage, text=True,
    )
    roots = [ROOT / "src", *paths.values()]
    prf = paths["polymem"] / "2dprf_sv/src/rtl"
    skip = {
        prf / "m_row_col.sv.bak",  # Duplicate PolyMem module.
        paths["common_cells"] / "src/deprecated/sram.sv",  # Use CVA6's sram.
        paths["axi"] / "src/axi_test.sv",  # Unused scoreboard with invalid %h operand.
    }
    for line in listing.splitlines():
        if not line:
            continue
        if line.startswith(("//", "+define+")):
            yield line
            continue
        prefix = "+incdir+" if line.startswith("+incdir+") else ""
        path = checked_path(Path(line.removeprefix(prefix)), roots)
        if path in skip:
            continue
        if path == prf / "memory_templates/true_dual_one_clock.sv":
            path = simulation_ram(path, stage)
        yield prefix + str(path)


def main():
    bender = os.environ.get("BENDER", "bender")
    if subprocess.check_output([bender, "--version"], text=True).strip() != "bender 0.30.0":
        raise SystemExit("Use Bender 0.30.0 for the V80 baseline")
    (BUILD / "ips").mkdir(parents=True, exist_ok=True)
    pins = [s.split() for s in LOCK.read_text().splitlines() if s and not s.startswith("#")]
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        paths = dict(pool.map(checkout, pins))
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
        stage = Path(tmp)
        lines = list(generate(bender, paths, stage))
        (stage / "soc.f").write_text("\n".join(lines) + "\n")
        (stage / "soc.f").replace(BUILD / "soc.f")
    print(f"Generated {BUILD / 'soc.f'} with {len(paths)} pinned dependencies")


if __name__ == "__main__":
    main()

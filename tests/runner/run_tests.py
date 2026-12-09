#!/usr/bin/env python3
"""
Shared test runner, builder, and performance metrics reporter for RISC-V cores (my.p0 - my.p8).
"""

import argparse
import json
import os
import shutil
import struct
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
BUILD_DIR = REPO_ROOT / "build"
TESTS_DIR = REPO_ROOT / "tests"
SUITES_DIR = TESTS_DIR / "suites"
RESULTS_DIR = BUILD_DIR / "results"

TOOLCHAIN_PREFIXES = [
    "riscv32-none-elf-",
    "riscv64-none-elf-",
    "riscv32-unknown-elf-",
    "riscv64-unknown-elf-",
    "riscv64-linux-gnu-",
]


def find_toolchain() -> Tuple[str, str]:
    env_prefix = os.environ.get("RISCV_PREFIX", "")
    candidates = [env_prefix] if env_prefix else TOOLCHAIN_PREFIXES
    for prefix in candidates:
        gcc = shutil.which(f"{prefix}gcc")
        objcopy = shutil.which(f"{prefix}objcopy")
        if gcc and objcopy:
            return gcc, objcopy
    sys.exit(
        "ERROR: No RISC-V cross-compiler found. Install gcc-riscv64-unknown-elf / "
        "binutils-riscv64-unknown-elf (Ubuntu) or pkgsCross.riscv32-embedded.buildPackages.gcc (NixOS), "
        "or set RISCV_PREFIX."
    )


def find_verilator() -> str:
    verilator = shutil.which("verilator")
    if not verilator:
        sys.exit("ERROR: 'verilator' not found on PATH.")
    return verilator


def load_core_meta(core_id: str) -> Dict[str, Any]:
    core_dir = REPO_ROOT / core_id
    meta_path = core_dir / "core.json"
    if not meta_path.is_file():
        sys.exit(f"ERROR: Core metadata not found at {meta_path}")
    with meta_path.open("r", encoding="utf-8") as f:
        meta = json.load(f)
    meta.setdefault("id", core_id)
    meta.setdefault("name", core_id)
    meta.setdefault("isa", "rv32i")
    meta.setdefault("retire_width", 1)
    meta.setdefault("suites", ["rv32i", "benchmarks"])
    return meta


def bin_to_hex(bin_path: Path, hex_path: Path) -> bool:
    data = bin_path.read_bytes()
    if not data:
        if hex_path.exists():
            hex_path.unlink()
        return False
    # Pad to 4-byte word boundary
    rem = len(data) % 4
    if rem:
        data += b"\x00" * (4 - rem)
    words = struct.unpack(f"<{len(data) // 4}I", data)
    hex_path.write_text("\n".join(f"{w:08x}" for w in words) + "\n", encoding="utf-8")
    return True


def compile_asm_test(
    asm_path: Path, suite: str, isa: str, gcc: str, objcopy: str
) -> Tuple[Path, Optional[Path]]:
    out_dir = BUILD_DIR / "tests" / isa / suite
    out_dir.mkdir(parents=True, exist_ok=True)
    stem = asm_path.stem
    elf_path = out_dir / f"{stem}.elf"
    imem_bin = out_dir / f"{stem}.imem.bin"
    dmem_bin = out_dir / f"{stem}.dmem.bin"
    imem_hex = out_dir / f"{stem}.imem.hex"
    dmem_hex = out_dir / f"{stem}.dmem.hex"

    link_ld = TESTS_DIR / "common" / "link.ld"
    macros_h = TESTS_DIR / "common" / "test_macros.h"

    deps = [asm_path, link_ld, macros_h]
    newest_dep = max(p.stat().st_mtime for p in deps)
    if imem_hex.exists() and imem_hex.stat().st_mtime >= newest_dep:
        return imem_hex, (dmem_hex if dmem_hex.exists() else None)

    cmd = [
        gcc,
        f"-march={isa}",
        "-mabi=ilp32",
        "-nostdlib",
        "-nostartfiles",
        "-Wl,--no-relax",
        "-T",
        str(link_ld),
        "-I",
        str(TESTS_DIR / "common"),
        "-x",
        "assembler-with-cpp",
        str(asm_path),
        "-o",
        str(elf_path),
    ]
    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        sys.exit(f"ERROR compiling {asm_path}:\n{res.stderr}")

    subprocess.run(
        [objcopy, "-O", "binary", "-j", ".text", str(elf_path), str(imem_bin)],
        check=True,
    )
    subprocess.run(
        [objcopy, "-O", "binary", "-j", ".data", str(elf_path), str(dmem_bin)],
        check=True,
    )

    bin_to_hex(imem_bin, imem_hex)
    has_dmem = bin_to_hex(dmem_bin, dmem_hex)
    return imem_hex, (dmem_hex if has_dmem else None)


def verilator_common_args(core_id: str, meta: Dict[str, Any]) -> List[str]:
    return [
        "-Wall",
        "--timescale",
        "1ns/1ps",
        "-Wno-DECLFILENAME",
        f"-DRETIRE_WIDTH={meta['retire_width']}",
        "-f",
        str(REPO_ROOT / "common" / "common.f"),
        "-f",
        str(REPO_ROOT / core_id / "files.f"),
        str(TESTS_DIR / "tb" / "core_tb.sv"),
        "--top-module",
        "core_tb",
    ]


def lint_core(core_id: str, meta: Dict[str, Any], verilator: str) -> None:
    cmd = [verilator, "--lint-only", "--timing"] + verilator_common_args(core_id, meta)
    print(f"[LINT] {core_id} ({meta['name']})")
    res = subprocess.run(cmd, cwd=REPO_ROOT)
    if res.returncode != 0:
        sys.exit(res.returncode)
    print(f"[LINT] {core_id}: CLEAN (0 errors, 0 warnings)")


def build_core(core_id: str, meta: Dict[str, Any], verilator: str, trace_vcd: bool) -> Path:
    core_build = BUILD_DIR / core_id
    obj_dir = core_build / "obj_dir"
    sim_bin = core_build / f"sim_{core_id}"
    core_build.mkdir(parents=True, exist_ok=True)

    cmd = [
        verilator,
        "--binary",
        "--timing",
        "-j",
        "0",
        "--Mdir",
        str(obj_dir),
        "-o",
        str(sim_bin),
    ]
    if trace_vcd:
        cmd.append("--trace")
    cmd += verilator_common_args(core_id, meta)

    print(f"[BUILD] {core_id} ({meta['name']})...")
    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        sys.stderr.write(res.stdout)
        sys.stderr.write(res.stderr)
        sys.exit(f"ERROR: Verilator build failed for {core_id}")
    return sim_bin


def discover_tests(
    suites: List[str], suite_filter: Optional[str], test_filter: Optional[str]
) -> List[Tuple[str, Path]]:
    selected_suites = [suite_filter] if suite_filter else suites
    tests: List[Tuple[str, Path]] = []
    for suite in selected_suites:
        suite_dir = SUITES_DIR / suite
        if not suite_dir.is_dir():
            print(f"WARNING: Suite directory not found: {suite_dir}", file=sys.stderr)
            continue
        for asm in sorted(suite_dir.glob("*.s")):
            if test_filter and (test_filter not in asm.stem and test_filter != f"{suite}/{asm.stem}"):
                continue
            tests.append((suite, asm))
    if not tests:
        sys.exit("ERROR: No matching tests found.")
    return tests


def run_single_test(
    sim_bin: Path,
    core_id: str,
    suite: str,
    asm_path: Path,
    imem_hex: Path,
    dmem_hex: Optional[Path],
    max_cycles: int,
    trace: bool,
    vcd: bool,
) -> Dict[str, Any]:
    cmd = [
        str(sim_bin),
        f"+IMEM={imem_hex}",
        f"+MAX_CYCLES={max_cycles}",
    ]
    if dmem_hex:
        cmd.append(f"+DMEM={dmem_hex}")
    if trace:
        cmd.append("+TRACE=1")
    if vcd:
        vcd_dir = BUILD_DIR / core_id / "vcd"
        vcd_dir.mkdir(parents=True, exist_ok=True)
        vcd_file = vcd_dir / f"{suite}_{asm_path.stem}.vcd"
        cmd.append(f"+VCD={vcd_file}")

    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    metrics: Optional[Dict[str, Any]] = None
    for line in res.stdout.splitlines():
        if line.startswith("METRICS_JSON: "):
            metrics = json.loads(line[len("METRICS_JSON: ") :])
        elif trace:
            print(line)

    if metrics is None:
        sys.stderr.write(res.stdout)
        sys.stderr.write(res.stderr)
        return {
            "suite": suite,
            "name": asm_path.stem,
            "status": "ERROR",
            "exit_code": res.returncode,
            "cycles": 0,
            "instret": 0,
            "stall_cycles": 0,
            "flush_cycles": 0,
            "branches": 0,
            "branches_taken": 0,
            "branch_mispreds": 0,
            "mix": {},
        }

    metrics["suite"] = suite
    metrics["name"] = asm_path.stem
    return metrics


def fmt_pct(num: int, den: int) -> str:
    if den <= 0:
        return "  -  "
    return f"{(100.0 * num / den):5.1f}%"


def print_report(core_id: str, meta: Dict[str, Any], results: List[Dict[str, Any]]) -> Dict[str, Any]:
    title = f"Test & Performance Report: {core_id} — {meta['name']}"
    sep = "=" * 106
    print(f"\n{sep}")
    print(title)
    print(sep)
    header = (
        f"{'Suite/Test':<26} {'Status':<10} {'Cycles':>8} {'Instret':>8} "
        f"{'CPI':>6} {'IPC':>6} {'Stall%':>7} {'Flush%':>7} {'BrCnt':>6} {'BrAcc%':>7}"
    )
    print(header)
    print("-" * 106)

    tot_cycles = 0
    tot_instret = 0
    tot_stalls = 0
    tot_flushes = 0
    tot_branches = 0
    tot_taken = 0
    tot_mispreds = 0
    tot_mix: Dict[str, int] = {
        "alu": 0,
        "load": 0,
        "store": 0,
        "branch": 0,
        "jump": 0,
        "upper": 0,
        "muldiv": 0,
        "csr": 0,
        "other": 0,
    }
    passed = 0

    for r in results:
        label = f"{r['suite']}/{r['name']}"
        status = r["status"]
        if status == "PASS":
            passed += 1
        elif status == "FAIL":
            code = r["exit_code"] & 0xFFFF
            status = f"FAIL(#{code})"

        cyc = r["cycles"]
        ins = r["instret"]
        cpi = (cyc / ins) if ins > 0 else 0.0
        ipc = (ins / cyc) if cyc > 0 else 0.0
        br = r["branches"]
        br_acc = fmt_pct(br - r["branch_mispreds"], br) if br > 0 else "  -  "

        print(
            f"{label:<26} {status:<10} {cyc:>8d} {ins:>8d} "
            f"{cpi:>6.2f} {ipc:>6.2f} {fmt_pct(r['stall_cycles'], cyc):>7} "
            f"{fmt_pct(r['flush_cycles'], cyc):>7} {br:>6d} {br_acc:>7}"
        )

        tot_cycles += cyc
        tot_instret += ins
        tot_stalls += r["stall_cycles"]
        tot_flushes += r["flush_cycles"]
        tot_branches += br
        tot_taken += r["branches_taken"]
        tot_mispreds += r["branch_mispreds"]
        for k, v in r.get("mix", {}).items():
            tot_mix[k] = tot_mix.get(k, 0) + v

    print("-" * 106)
    agg_cpi = (tot_cycles / tot_instret) if tot_instret > 0 else 0.0
    agg_ipc = (tot_instret / tot_cycles) if tot_cycles > 0 else 0.0
    agg_br_acc = fmt_pct(tot_branches - tot_mispreds, tot_branches) if tot_branches > 0 else "  -  "
    summary_status = f"{passed}/{len(results)} PASS"
    print(
        f"{'TOTAL':<26} {summary_status:<10} {tot_cycles:>8d} {tot_instret:>8d} "
        f"{agg_cpi:>6.2f} {agg_ipc:>6.2f} {fmt_pct(tot_stalls, tot_cycles):>7} "
        f"{fmt_pct(tot_flushes, tot_cycles):>7} {tot_branches:>6d} {agg_br_acc:>7}"
    )

    # Instruction Mix Breakdown
    print(f"\nDynamic Instruction Mix ({tot_instret} retired instructions):")
    mix_parts = []
    for k in ["alu", "load", "store", "branch", "jump", "upper", "muldiv", "csr", "other"]:
        cnt = tot_mix.get(k, 0)
        if cnt > 0 or k in ("alu", "load", "store", "branch", "jump", "upper"):
            pct = (100.0 * cnt / tot_instret) if tot_instret > 0 else 0.0
            mix_parts.append(f"{k.upper()}: {cnt} ({pct:.1f}%)")
    print("  " + " | ".join(mix_parts))
    if tot_branches > 0:
        taken_pct = 100.0 * tot_taken / tot_branches
        print(
            f"  Branches: {tot_branches} total, {tot_taken} taken ({taken_pct:.1f}%), "
            f"{tot_mispreds} mispredicted"
        )
    print(sep)

    return {
        "core": meta,
        "summary": {
            "passed": passed,
            "total": len(results),
            "cycles": tot_cycles,
            "instret": tot_instret,
            "cpi": round(agg_cpi, 4),
            "ipc": round(agg_ipc, 4),
            "stall_cycles": tot_stalls,
            "flush_cycles": tot_flushes,
            "branches": tot_branches,
            "branches_taken": tot_taken,
            "branch_mispreds": tot_mispreds,
            "mix": tot_mix,
        },
        "tests": results,
    }


def compare_cores() -> None:
    if not RESULTS_DIR.is_dir():
        sys.exit("No saved results found in build/results/. Run 'make test CORE=my.p0' first.")
    files = sorted(RESULTS_DIR.glob("*.json"))
    if not files:
        sys.exit("No saved results found in build/results/.")

    sep = "=" * 108
    print(f"\n{sep}")
    print("Cross-Core Performance Comparison")
    print(sep)
    print(
        f"{'Core':<10} {'Architecture':<32} {'Pass':<8} {'Cycles':>8} {'Instret':>8} "
        f"{'CPI':>6} {'IPC':>6} {'Stall%':>7} {'Flush%':>7} {'BrAcc%':>7}"
    )
    print("-" * 108)
    for fpath in files:
        data = json.loads(fpath.read_text(encoding="utf-8"))
        c = data["core"]
        s = data["summary"]
        cyc = s["cycles"]
        br = s["branches"]
        br_acc = fmt_pct(br - s["branch_mispreds"], br) if br > 0 else "  -  "
        print(
            f"{c['id']:<10} {c['name'][:32]:<32} {s['passed']}/{s['total']:<5} "
            f"{cyc:>8d} {s['instret']:>8d} {s['cpi']:>6.2f} {s['ipc']:>6.2f} "
            f"{fmt_pct(s['stall_cycles'], cyc):>7} {fmt_pct(s['flush_cycles'], cyc):>7} {br_acc:>7}"
        )
    print(sep)


def main() -> None:
    parser = argparse.ArgumentParser(description="Shared RISC-V Core Test & Metrics Runner")
    parser.add_argument("--core", help="Core directory ID (e.g., my.p0)")
    parser.add_argument("--suite", help="Run only a specific suite (e.g., rv32i, benchmarks)")
    parser.add_argument("--test", help="Filter tests by name substring (e.g., 05_branches)")
    parser.add_argument("--max-cycles", type=int, default=50000, help="Max simulation cycles per test")
    parser.add_argument("--trace", action="store_true", help="Print cycle-by-cycle commit trace")
    parser.add_argument("--vcd", action="store_true", help="Enable VCD waveform dump under build/<core>/vcd/")
    parser.add_argument("--lint", action="store_true", help="Run Verilator lint only")
    parser.add_argument("--compare", action="store_true", help="Compare saved results across cores")
    args = parser.parse_args()

    if args.compare:
        compare_cores()
        return

    if not args.core:
        sys.exit("ERROR: Specify --core <id> (e.g., --core my.p0) or --compare.")

    meta = load_core_meta(args.core)
    verilator = find_verilator()

    if args.lint:
        lint_core(args.core, meta, verilator)
        return

    gcc, objcopy = find_toolchain()
    tests = discover_tests(meta["suites"], args.suite, args.test)

    compiled: List[Tuple[str, Path, Path, Optional[Path]]] = []
    for suite, asm_path in tests:
        imem_hex, dmem_hex = compile_asm_test(asm_path, suite, meta["isa"], gcc, objcopy)
        compiled.append((suite, asm_path, imem_hex, dmem_hex))

    sim_bin = build_core(args.core, meta, verilator, trace_vcd=args.vcd)

    results: List[Dict[str, Any]] = []
    for suite, asm_path, imem_hex, dmem_hex in compiled:
        res = run_single_test(
            sim_bin=sim_bin,
            core_id=args.core,
            suite=suite,
            asm_path=asm_path,
            imem_hex=imem_hex,
            dmem_hex=dmem_hex,
            max_cycles=args.max_cycles,
            trace=args.trace,
            vcd=args.vcd,
        )
        results.append(res)

    report = print_report(args.core, meta, results)

    # Save full-suite results for cross-core comparison
    if not args.suite and not args.test:
        RESULTS_DIR.mkdir(parents=True, exist_ok=True)
        out_json = RESULTS_DIR / f"{args.core}.json"
        out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"Saved metrics snapshot to {out_json.relative_to(REPO_ROOT)}")

    if report["summary"]["passed"] != report["summary"]["total"]:
        sys.exit(1)


if __name__ == "__main__":
    main()

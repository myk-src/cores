#!/usr/bin/env python3
"""
Realtime Project Directory + SystemVerilog Module Hierarchy & Datapath Diagram.

Designed for Ghostty (standalone or inside tmux) + Neovim + NixOS:
  Python SV/dir scanner -> D2 -> SVG (d2 --layout=elk) -> PNG (resvg) -> Kitty graphics (chafa / kitten icat)

Zero Python third-party dependencies (stdlib only).
"""

from __future__ import annotations

import argparse
import fcntl
import os
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time
import tty
from collections import defaultdict, deque
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

IGNORE_DIRS = {
    ".git",
    "build",
    "__pycache__",
    ".cache",
    ".direnv",
    "result",
    "node_modules",
    ".venv",
    "venv",
}
IGNORE_EXTS = {".pyc", ".pyo", ".vcd", ".fst", ".o", ".d", ".log"}

SV_KEYWORDS = {
    "input", "output", "inout", "wire", "reg", "logic", "bit", "byte",
    "shortint", "int", "longint", "integer", "time", "real", "shortreal",
    "string", "signed", "unsigned", "parameter", "localparam", "typedef",
    "enum", "struct", "packed", "unpacked", "union", "begin", "end",
    "if", "else", "case", "casex", "casez", "unique", "priority", "default",
    "endcase", "for", "while", "repeat", "forever", "always", "always_ff",
    "always_comb", "always_latch", "initial", "final", "assign", "generate",
    "endgenerate", "genvar", "function", "endfunction", "task", "endtask",
    "module", "endmodule", "interface", "endinterface", "package", "endpackage",
    "posedge", "negedge", "or", "and", "not", "return", "void", "automatic",
    "static", "const", "var", "ref",
}

CLK_RST_NAMES = {"clk", "clock", "rst", "rst_n", "reset", "reset_n", "areset_n"}


# ---------------------------------------------------------------------------
# Data Models
# ---------------------------------------------------------------------------

@dataclass
class Port:
    direction: str  # input | output | inout
    name: str
    width: str = ""


@dataclass
class Instance:
    module_type: str
    inst_name: str
    params: Dict[str, str] = field(default_factory=dict)
    port_conns: Dict[str, str] = field(default_factory=dict)


@dataclass
class SVModule:
    name: str
    rel_path: str
    top_dir: str
    includes: List[str] = field(default_factory=list)
    ports: List[Port] = field(default_factory=list)
    instances: List[Instance] = field(default_factory=list)
    body: str = ""

    @property
    def port_dir_map(self) -> Dict[str, str]:
        return {p.name: p.direction for p in self.ports}


@dataclass
class SignalEdge:
    src_inst: str
    dst_inst: str
    signals: List[str]


@dataclass
class RepoSnapshot:
    root: Path
    core: str
    available_cores: List[str]
    tree: Dict[str, List[Tuple[str, Path]]]
    root_files: List[Path]
    git_status: Dict[str, str]
    recent_files: Set[str]
    modules_by_name: Dict[str, SVModule]
    modules_by_file: Dict[str, List[SVModule]]
    all_modules: List[SVModule]
    top_module: Optional[SVModule]
    tb_module: Optional[SVModule]
    connections: List[SignalEdge]


@dataclass
class TermGeometry:
    cols: int
    rows: int
    xpixel: int
    ypixel: int


# ---------------------------------------------------------------------------
# SystemVerilog Parser
# ---------------------------------------------------------------------------

def strip_sv_comments(text: str) -> str:
    """Strip /* ... */ and // ... comments while preserving string literals."""
    out: List[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"':
            j = i + 1
            while j < n:
                if text[j] == "\\" and j + 1 < n:
                    j += 2
                elif text[j] == '"':
                    j += 1
                    break
                else:
                    j += 1
            out.append(text[i:j])
            i = j
        elif ch == "/" and i + 1 < n and text[i + 1] == "/":
            j = text.find("\n", i + 2)
            if j == -1:
                break
            out.append("\n")
            i = j + 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "*":
            j = text.find("*/", i + 2)
            if j == -1:
                break
            out.append(" ")
            i = j + 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def find_matching_paren(text: str, open_idx: int) -> int:
    depth = 0
    i = open_idx
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"':
            i += 1
            while i < n:
                if text[i] == "\\" and i + 1 < n:
                    i += 2
                elif text[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def split_top_level(text: str, sep: str = ",") -> List[str]:
    parts: List[str] = []
    buf: List[str] = []
    depth = 0
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"':
            j = i + 1
            while j < n:
                if text[j] == "\\" and j + 1 < n:
                    j += 2
                elif text[j] == '"':
                    j += 1
                    break
                else:
                    j += 1
            buf.append(text[i:j])
            i = j
            continue
        if ch in "([{":
            depth += 1
            buf.append(ch)
        elif ch in ")]}":
            depth = max(0, depth - 1)
            buf.append(ch)
        elif ch == sep and depth == 0:
            parts.append("".join(buf).strip())
            buf = []
        else:
            buf.append(ch)
        i += 1
    tail = "".join(buf).strip()
    if tail:
        parts.append(tail)
    return parts


def parse_ports(port_blob: str) -> List[Port]:
    ports: List[Port] = []
    current_dir = ""
    for item in split_top_level(port_blob, ","):
        if not item:
            continue
        item = item.split("=")[0].strip()
        m_dir = re.match(r"^(input|output|inout)\b(.*)$", item, re.S)
        if m_dir:
            current_dir = m_dir.group(1)
            rest = m_dir.group(2).strip()
        else:
            rest = item
        if not current_dir:
            continue
        rest_no_unpacked = re.sub(r"(\s*\[[^\]]*\])+\s*$", "", rest).strip()
        tokens = re.findall(r"[A-Za-z_]\w*", rest_no_unpacked)
        if not tokens:
            continue
        name = tokens[-1]
        if name in SV_KEYWORDS:
            continue
        widths = re.findall(r"\[[^\]]+\]", rest)
        ports.append(Port(direction=current_dir, name=name, width="".join(widths)))
    return ports


def parse_named_bindings(blob: str) -> Dict[str, str]:
    bindings: Dict[str, str] = {}
    i = 0
    n = len(blob)
    while i < n:
        m = re.search(r"\.([A-Za-z_]\w*)\s*\(", blob[i:])
        if not m:
            break
        pname = m.group(1)
        open_idx = i + m.end() - 1
        close_idx = find_matching_paren(blob, open_idx)
        if close_idx == -1:
            break
        expr = " ".join(blob[open_idx + 1 : close_idx].split())
        bindings[pname] = expr
        i = close_idx + 1
    return bindings


def parse_sv_file(path: Path, root: Path) -> List[SVModule]:
    try:
        raw = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []

    includes = re.findall(r'`include\s+"([^"]+)"', raw)
    clean = strip_sv_comments(raw)
    rel_path = path.relative_to(root).as_posix()
    top_dir = rel_path.split("/")[0] if "/" in rel_path else "."

    modules: List[SVModule] = []
    pos = 0
    n = len(clean)
    mod_re = re.compile(r"\bmodule\s+(?:(?:automatic|static)\s+)?([A-Za-z_]\w*)\b")
    while pos < n:
        m = mod_re.search(clean, pos)
        if not m:
            break
        mod_name = m.group(1)
        idx = m.end()
        while idx < n and clean[idx].isspace():
            idx += 1
        if idx < n and clean[idx] == "#":
            idx += 1
            while idx < n and clean[idx].isspace():
                idx += 1
            if idx < n and clean[idx] == "(":
                close_p = find_matching_paren(clean, idx)
                if close_p == -1:
                    break
                idx = close_p + 1
        while idx < n and clean[idx].isspace():
            idx += 1
        port_blob = ""
        if idx < n and clean[idx] == "(":
            close_p = find_matching_paren(clean, idx)
            if close_p == -1:
                break
            port_blob = clean[idx + 1 : close_p]
            idx = close_p + 1
        semi = clean.find(";", idx)
        if semi == -1:
            break
        end_m = re.search(r"\bendmodule\b", clean[semi + 1 :])
        if not end_m:
            body = clean[semi + 1 :]
            pos = n
        else:
            body = clean[semi + 1 : semi + 1 + end_m.start()]
            pos = semi + 1 + end_m.end()

        modules.append(
            SVModule(
                name=mod_name,
                rel_path=rel_path,
                top_dir=top_dir,
                includes=includes,
                ports=parse_ports(port_blob),
                body=body,
            )
        )
    return modules


def extract_instances(mod: SVModule, known_modules: Set[str]) -> List[Instance]:
    if not known_modules:
        return []
    body = mod.body
    n = len(body)
    alt = "|".join(re.escape(k) for k in sorted(known_modules, key=len, reverse=True))
    inst_head = re.compile(rf"(?<![A-Za-z0-9_`.])({alt})\b")

    instances: List[Instance] = []
    pos = 0
    while pos < n:
        m = inst_head.search(body, pos)
        if not m:
            break
        mtype = m.group(1)
        idx = m.end()
        while idx < n and body[idx].isspace():
            idx += 1
        params: Dict[str, str] = {}
        if idx < n and body[idx] == "#":
            idx += 1
            while idx < n and body[idx].isspace():
                idx += 1
            if idx < n and body[idx] == "(":
                close_p = find_matching_paren(body, idx)
                if close_p == -1:
                    pos = m.end()
                    continue
                params = parse_named_bindings(body[idx + 1 : close_p])
                idx = close_p + 1
        while idx < n and body[idx].isspace():
            idx += 1
        m_iname = re.match(r"([A-Za-z_]\w*)\b", body[idx:])
        if not m_iname or m_iname.group(1) in SV_KEYWORDS:
            pos = m.end()
            continue
        iname = m_iname.group(1)
        idx += m_iname.end()
        while idx < n and body[idx].isspace():
            idx += 1
        if idx >= n or body[idx] != "(":
            pos = m.end()
            continue
        close_ports = find_matching_paren(body, idx)
        if close_ports == -1:
            pos = m.end()
            continue
        port_blob = body[idx + 1 : close_ports]
        after = close_ports + 1
        while after < n and body[after].isspace():
            after += 1
        if after < n and body[after] == ";":
            port_conns = parse_named_bindings(port_blob)
            instances.append(
                Instance(
                    module_type=mtype,
                    inst_name=iname,
                    params=params,
                    port_conns=port_conns,
                )
            )
            pos = after + 1
        else:
            pos = m.end()
    return instances


# ---------------------------------------------------------------------------
# Signal / Datapath Connection Inference
# ---------------------------------------------------------------------------

def extract_identifiers(expr: str) -> Set[str]:
    cleaned = re.sub(r'"[^"]*"', " ", expr)
    cleaned = re.sub(r"`[A-Za-z_]\w*", " ", cleaned)
    cleaned = re.sub(r"\b\d+\s*'[bBdDhHoO][0-9a-fA-F_xXzZ?]+", " ", cleaned)
    cleaned = re.sub(r"'[01xXzZ]", " ", cleaned)
    cleaned = re.sub(r"\$[A-Za-z_]\w*", " ", cleaned)
    ids = set(re.findall(r"\b[A-Za-z_]\w*\b", cleaned))
    return {x for x in ids if x not in SV_KEYWORDS and not x.isupper()}


def parse_parent_net_deps(body: str) -> Dict[str, Set[str]]:
    deps: Dict[str, Set[str]] = defaultdict(set)

    for m in re.finditer(r"\bassign\s+([A-Za-z_]\w*)(?:\s*\[[^\]]*\])*\s*=\s*([^;]+);", body):
        lhs = m.group(1)
        rhs_ids = extract_identifiers(m.group(2))
        rhs_ids.discard(lhs)
        if rhs_ids:
            deps[lhs].update(rhs_ids)

    for m in re.finditer(r"\balways_comb\b(.*?)(?=\balways_|\bassign\b|\bmodule\b|\bendmodule\b|$)", body, re.S):
        blk = m.group(1)
        for am in re.finditer(r"\b([A-Za-z_]\w*)(?:\s*\[[^\]]*\])*\s*=\s*([^;]+);", blk):
            lhs = am.group(1)
            if lhs in SV_KEYWORDS:
                continue
            rhs_ids = extract_identifiers(am.group(2))
            rhs_ids.discard(lhs)
            if rhs_ids:
                deps[lhs].update(rhs_ids)

    return deps


def infer_instance_connections(
    parent: SVModule,
    modules_by_name: Dict[str, SVModule],
    show_clk: bool = False,
) -> List[SignalEdge]:
    if not parent.instances:
        return []

    sig_drivers: Dict[str, Set[str]] = defaultdict(set)
    inst_reads: Dict[str, Set[str]] = defaultdict(set)

    for inst in parent.instances:
        child_mod = modules_by_name.get(inst.module_type)
        dir_map = child_mod.port_dir_map if child_mod else {}
        for pname, expr in inst.port_conns.items():
            pdir = dir_map.get(pname, "")
            sigs = extract_identifiers(expr)
            if not show_clk:
                sigs -= CLK_RST_NAMES
            if pdir == "output":
                for s in sigs:
                    sig_drivers[s].add(inst.inst_name)
            elif pdir == "input":
                for s in sigs:
                    inst_reads[inst.inst_name].add(s)
            elif pdir == "inout":
                for s in sigs:
                    sig_drivers[s].add(inst.inst_name)
                    inst_reads[inst.inst_name].add(s)

    net_deps = parse_parent_net_deps(parent.body)
    fwd: Dict[str, Set[str]] = defaultdict(set)
    for lhs, rhs_set in net_deps.items():
        for r in rhs_set:
            if not show_clk and r in CLK_RST_NAMES:
                continue
            fwd[r].add(lhs)

    edge_signals: Dict[Tuple[str, str], List[str]] = defaultdict(list)
    inst_order = {inst.inst_name: i for i, inst in enumerate(parent.instances)}

    for drv_sig, drivers in sig_drivers.items():
        visited: Dict[str, str] = {drv_sig: drv_sig}
        q: deque[Tuple[str, str, int]] = deque([(drv_sig, drv_sig, 0)])
        while q:
            cur, label, depth = q.popleft()
            if depth >= 3:
                continue
            for nxt in sorted(fwd.get(cur, set())):
                if nxt in visited:
                    continue
                better_label = (
                    nxt
                    if (cur.endswith("_dout") or cur.endswith("_rdata") or cur == "result")
                    else label
                )
                visited[nxt] = better_label
                q.append((nxt, better_label, depth + 1))

        for dst_inst, reads in inst_reads.items():
            matched = [visited[r] for r in sorted(reads) if r in visited]
            if not matched:
                continue
            for src_inst in drivers:
                if src_inst == dst_inst:
                    continue
                for lbl in matched:
                    if lbl not in edge_signals[(src_inst, dst_inst)]:
                        edge_signals[(src_inst, dst_inst)].append(lbl)

    edges = [
        SignalEdge(src_inst=s, dst_inst=d, signals=sigs)
        for (s, d), sigs in edge_signals.items()
    ]
    edges.sort(key=lambda e: (inst_order.get(e.src_inst, 999), inst_order.get(e.dst_inst, 999)))
    return edges


# ---------------------------------------------------------------------------
# Workspace & Git Scanner
# ---------------------------------------------------------------------------

def get_git_status(root: Path) -> Dict[str, str]:
    status: Dict[str, str] = {}
    try:
        res = subprocess.run(
            ["git", "status", "--porcelain", "-uall"],
            cwd=str(root),
            capture_output=True,
            text=True,
            timeout=2,
        )
        if res.returncode != 0:
            return status
        for line in res.stdout.splitlines():
            if len(line) < 4:
                continue
            xy = line[:2]
            rel = line[3:].strip()
            if " -> " in rel:
                rel = rel.split(" -> ", 1)[1]
            if "?" in xy:
                code = "?"
            elif "A" in xy:
                code = "A"
            elif "D" in xy:
                code = "D"
            else:
                code = "M"
            status[rel] = code
    except (OSError, subprocess.SubprocessError):
        pass
    return status


def discover_cores(root: Path) -> List[str]:
    cores: List[str] = []
    for entry in sorted(root.iterdir()):
        if entry.is_dir() and not entry.name.startswith("."):
            if (entry / "core.json").exists() or (entry / "files.f").exists() or (entry / "rtl").is_dir():
                if entry.name not in ("common", "tests"):
                    cores.append(entry.name)
    return cores


def scan_repo(root: Path, requested_core: Optional[str], show_clk: bool = False) -> RepoSnapshot:
    now = time.time()
    cores = discover_cores(root)
    core = requested_core or (cores[0] if cores else "")

    tree: Dict[str, List[Tuple[str, Path]]] = defaultdict(list)
    root_files: List[Path] = []
    recent_files: Set[str] = set()
    sv_files: List[Path] = []

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(
            d for d in dirnames if d not in IGNORE_DIRS and not d.startswith(".")
        )
        dp = Path(dirpath)
        for fn in sorted(filenames):
            if fn.startswith("."):
                continue
            fp = dp / fn
            if fp.suffix in IGNORE_EXTS:
                continue
            rel = fp.relative_to(root).as_posix()
            try:
                if now - fp.stat().st_mtime <= 12.0:
                    recent_files.add(rel)
            except OSError:
                pass
            parts = rel.split("/")
            if len(parts) == 1:
                root_files.append(fp)
            else:
                tree[parts[0]].append(("/".join(parts[1:]), fp))
            if fp.suffix == ".sv":
                sv_files.append(fp)

    active_top_dirs = {"common", "tests"}
    if core:
        active_top_dirs.add(core)

    all_modules: List[SVModule] = []
    modules_by_file: Dict[str, List[SVModule]] = defaultdict(list)
    modules_by_name: Dict[str, SVModule] = {}

    for fp in sv_files:
        mods = parse_sv_file(fp, root)
        for m in mods:
            all_modules.append(m)
            modules_by_file[m.rel_path].append(m)
            if m.top_dir in active_top_dirs or m.name not in modules_by_name:
                if m.top_dir == core or m.name not in modules_by_name:
                    modules_by_name[m.name] = m

    known_names = set(modules_by_name.keys())
    for m in all_modules:
        m.instances = extract_instances(m, known_names)

    top_module = None
    tb_module = None
    for m in all_modules:
        if m.name == "top" and (not core or m.top_dir == core):
            top_module = m
        elif m.top_dir == "tests" and m.instances:
            tb_module = m
    if top_module is None:
        top_module = modules_by_name.get("top")

    connections = (
        infer_instance_connections(top_module, modules_by_name, show_clk=show_clk)
        if top_module
        else []
    )

    return RepoSnapshot(
        root=root,
        core=core,
        available_cores=cores,
        tree=dict(tree),
        root_files=root_files,
        git_status=get_git_status(root),
        recent_files=recent_files,
        modules_by_name=modules_by_name,
        modules_by_file=dict(modules_by_file),
        all_modules=all_modules,
        top_module=top_module,
        tb_module=tb_module,
        connections=connections,
    )


# ---------------------------------------------------------------------------
# D2 Diagram Generator (views: all | dirs | datapath)
# ---------------------------------------------------------------------------

def d2_id(s: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9_]", "_", s)
    if not cleaned or cleaned[0].isdigit():
        cleaned = "n_" + cleaned
    return cleaned


def d2_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def d2_label(*lines: str) -> str:
    return "\\n".join(d2_escape(ln) for ln in lines if ln)


def param_tag(inst: Instance) -> str:
    val = inst.params.get("PLUSARG_NAME", "").strip('"')
    return val if val else ""


def node_style_lines(rel_path: str, snap: RepoSnapshot, base_fill: str, base_stroke: str, indent: str) -> List[str]:
    g = snap.git_status.get(rel_path, "")
    hot = rel_path in snap.recent_files
    stroke = base_stroke
    fill = base_fill
    stroke_w = 2
    if hot:
        stroke = "#f0b72f"
        stroke_w = 3
    elif g == "M":
        stroke = "#d29922"
        stroke_w = 3
    elif g in ("A", "?"):
        stroke = "#bc8cff"
        stroke_w = 3
    return [
        f'{indent}style.fill: "{fill}"',
        f'{indent}style.stroke: "{stroke}"',
        f'{indent}style.stroke-width: {stroke_w}',
        f'{indent}style.font-color: "#f0f6fc"',
        f'{indent}style.border-radius: 6',
    ]


def generate_d2(snap: RepoSnapshot, view: str, direction: str) -> str:
    lines: List[str] = [
        "# Auto-generated by tools/live_diagram.py",
        f"direction: {direction}",
        "",
    ]

    mod_node_paths: Dict[str, str] = {}

    if view in ("all", "dirs"):
        dir_order: List[str] = []
        for pref in ["tests", snap.core, "common"]:
            if pref and pref in snap.tree and pref not in dir_order:
                dir_order.append(pref)
        for td in sorted(snap.tree.keys()):
            # In multi-core repos, keep non-active cores collapsed or included cleanly
            if td not in dir_order:
                dir_order.append(td)

        # Palette per directory role (dark-mode friendly for Ghostty)
        palettes = {
            snap.core: ("#122033", "#4ea1ff", "#1c3350", "#79c0ff"),
            "common":  ("#11241c", "#3fb950", "#19382a", "#56d364"),
            "tests":   ("#22162e", "#a371f7", "#311f42", "#d2a8ff"),
        }
        default_pal = ("#1c2128", "#768390", "#272e38", "#adbac7")

        for td in dir_order:
            cid = d2_id(f"dir_{td}")
            c_fill, c_stroke, n_fill, n_stroke = palettes.get(td, default_pal)

            # Collapse inactive sibling cores (e.g. my.p1 when viewing my.p0) into compact cards
            if td in snap.available_cores and td != snap.core:
                lines.append(f'{cid}: "{d2_escape(td)}/ ({len(snap.tree[td])} files)" {{')
                lines.append('  style.fill: "#1c2128"')
                lines.append('  style.stroke: "#6e7681"')
                lines.append('  style.stroke-dash: 4')
                lines.append('  style.font-color: "#8b949e"')
                lines.append("}")
                lines.append("")
                continue

            lines.append(f'{cid}: "{d2_escape(td)}/" {{')
            lines.append(f'  style.fill: "{c_fill}"')
            lines.append(f'  style.stroke: "{c_stroke}"')
            lines.append('  style.font-color: "#e6edf3"')
            lines.append("  style.border-radius: 8")

            # Group by first subdirectory
            by_sub: Dict[str, List[Tuple[str, Path]]] = defaultdict(list)
            for sub_rel, fp in snap.tree[td]:
                parts = sub_rel.split("/")
                sub = parts[0] if len(parts) > 1 else ""
                by_sub[sub].append((sub_rel, fp))

            # Direct files under top_dir (e.g. files.f, common.f, core.json)
            for sub_rel, fp in by_sub.get("", []):
                if fp.suffix in (".f", ".json", ".py", ".sv", ".svh"):
                    rel = fp.relative_to(snap.root).as_posix()
                    badge = f" [{snap.git_status[rel]}]" if rel in snap.git_status else ""
                    fid = d2_id(f"file_{sub_rel}")
                    lines.append(f'  {fid}: "{d2_escape(sub_rel + badge)}" {{')
                    lines.extend(node_style_lines(rel, snap, "#21262d", "#6e7681", "    "))
                    lines.append("  }")

            # Subdirectories
            for sub in sorted(k for k in by_sub.keys() if k != ""):
                items = by_sub[sub]
                sid = d2_id(f"sub_{sub}")
                # Collapse bulky subdirs (e.g. tests/suites with dozens of assembly tests)
                if len(items) > 10:
                    groups = sorted({p.split("/")[1] for p, _ in items if "/" in p})
                    detail = ", ".join(groups[:4])
                    lbl = d2_label(f"{sub}/", f"({len(items)} files: {detail})") if detail else d2_escape(f"{sub}/ ({len(items)} files)")
                    lines.append(f'  {sid}: "{lbl}" {{')
                    lines.append('    style.fill: "#21262d"')
                    lines.append('    style.stroke: "#6e7681"')
                    lines.append('    style.font-color: "#8b949e"')
                    lines.append("    style.border-radius: 6")
                    lines.append("  }")
                    continue

                lines.append(f'  {sid}: "{d2_escape(sub)}/" {{')
                lines.append('    style.fill: "#0d1117"')
                lines.append(f'    style.stroke: "{c_stroke}"')
                lines.append('    style.font-color: "#c9d1d9"')
                lines.append("    style.border-radius: 6")

                for sub_rel, fp in items:
                    rel = fp.relative_to(snap.root).as_posix()
                    short_name = "/".join(sub_rel.split("/")[1:])
                    g = snap.git_status.get(rel, "")
                    badge = f" [{g}]" if g else ""
                    hot = " *" if rel in snap.recent_files else ""
                    mods = snap.modules_by_file.get(rel, [])
                    if mods:
                        for m in mods:
                            mid = d2_id(f"mod_{m.name}")
                            nin = sum(1 for p in m.ports if p.direction == "input")
                            nout = sum(1 for p in m.ports if p.direction == "output")
                            lbl = d2_label(f"{m.name}{badge}{hot}", f"{short_name} ({nin}i/{nout}o)")
                            lines.append(f'    {mid}: "{lbl}" {{')
                            lines.extend(node_style_lines(rel, snap, n_fill, n_stroke, "      "))
                            lines.append("    }")
                            mod_node_paths[f"{m.top_dir}:{m.name}"] = f"{cid}.{sid}.{mid}"
                    else:
                        fid = d2_id(f"file_{short_name}")
                        lbl = d2_escape(f"{short_name}{badge}{hot}")
                        lines.append(f'    {fid}: "{lbl}" {{')
                        lines.extend(node_style_lines(rel, snap, "#21262d", "#6e7681", "      "))
                        lines.append("    }")
                lines.append("  }")
            lines.append("}")
            lines.append("")

        # Module instantiation edges across directories
        lines.append("# SystemVerilog Instantiation Hierarchy")
        for m in snap.modules_by_name.values():
            src_path = mod_node_paths.get(f"{m.top_dir}:{m.name}")
            if not src_path:
                continue
            for inst in m.instances:
                tgt = snap.modules_by_name.get(inst.module_type)
                if not tgt:
                    continue
                dst_path = mod_node_paths.get(f"{tgt.top_dir}:{tgt.name}")
                if not dst_path:
                    continue
                ptag = param_tag(inst)
                lbl = f"{inst.inst_name} ({ptag})" if ptag else inst.inst_name
                lines.append(f'{src_path} -> {dst_path}: "{d2_escape(lbl)}" {{')
                lines.append('  style.stroke: "#8b949e"')
                lines.append('  style.font-color: "#c9d1d9"')
                lines.append("}")
        lines.append("")

    if view in ("all", "datapath") and snap.top_module:
        dp_title = f"{snap.core + '/' if snap.core else ''}{snap.top_module.name} Datapath & Signal Connections"
        lines.append(f'datapath: "{d2_escape(dp_title)}" {{')
        lines.append('  style.fill: "#0f1722"')
        lines.append('  style.stroke: "#388bfd"')
        lines.append('  style.font-color: "#e6edf3"')
        lines.append("  style.border-radius: 8")

        for inst in snap.top_module.instances:
            iid = d2_id(inst.inst_name)
            child = snap.modules_by_name.get(inst.module_type)
            ptag = param_tag(inst)
            sub_lbl = f":{inst.module_type}" + (f" [{ptag}]" if ptag else "")
            if child:
                rel = child.rel_path
                is_core_mod = child.top_dir == snap.core
                fill = "#1c3350" if is_core_mod else "#19382a"
                stroke = "#79c0ff" if is_core_mod else "#56d364"
                g = snap.git_status.get(rel, "")
                badge = f" [{g}]" if g else ""
            else:
                rel = ""
                fill, stroke, badge = "#21262d", "#8b949e", ""
            lbl = d2_label(f"{inst.inst_name}{badge}", sub_lbl)
            lines.append(f'  {iid}: "{lbl}" {{')
            lines.extend(node_style_lines(rel, snap, fill, stroke, "    "))
            lines.append("  }")

        for e in snap.connections:
            sigs = ", ".join(e.signals[:4]) + ("…" if len(e.signals) > 4 else "")
            lines.append(f'  {d2_id(e.src_inst)} -> {d2_id(e.dst_inst)}: "{d2_escape(sigs)}" {{')
            lines.append('    style.stroke: "#58a6ff"')
            lines.append('    style.font-color: "#a5d6ff"')
            lines.append("  }")
        lines.append("}")
        lines.append("")

    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Terminal Geometry, Auto-Direction & Image Rendering (Ghostty + tmux)
# ---------------------------------------------------------------------------

def get_term_geometry() -> TermGeometry:
    cols, rows = shutil.get_terminal_size((100, 36))
    xpixel, ypixel = 0, 0
    if sys.stdout.isatty():
        try:
            packed = fcntl.ioctl(sys.stdout.fileno(), termios.TIOCGWINSZ, b"\x00" * 8)
            r, c, xp, yp = struct.unpack("HHHH", packed)
            if c > 0 and r > 0:
                cols, rows = c, r
            xpixel, ypixel = xp, yp
        except OSError:
            pass
    # Fallback pixel estimate when terminal/tmux reports 0x0 pixels
    if xpixel <= 0 or ypixel <= 0:
        xpixel = cols * 12
        ypixel = rows * 24
    return TermGeometry(cols=cols, rows=rows, xpixel=xpixel, ypixel=ypixel)


def resolve_direction(pref: str, geom: TermGeometry) -> str:
    if pref in ("right", "down"):
        return pref
    # Use actual pixel aspect ratio (Ghostty reports accurate pixels; fallback uses ~1:2 cell ratio)
    aspect = geom.xpixel / max(1, geom.ypixel)
    return "right" if aspect >= 1.15 else "down"


def parse_svg_dimensions(svg_path: Path) -> Tuple[float, float]:
    try:
        head = svg_path.read_text(encoding="utf-8", errors="replace")[:4096]
    except OSError:
        return (1200.0, 800.0)
    m = re.search(r'viewBox\s*=\s*"[\d.\-]+\s+[\d.\-]+\s+([\d.]+)\s+([\d.]+)"', head)
    if m:
        return (max(1.0, float(m.group(1))), max(1.0, float(m.group(2))))
    mw = re.search(r'\bwidth\s*=\s*"([\d.]+)', head)
    mh = re.search(r'\bheight\s*=\s*"([\d.]+)', head)
    if mw and mh:
        return (max(1.0, float(mw.group(1))), max(1.0, float(mh.group(1))))
    return (1200.0, 800.0)


def clear_kitty_graphics(in_tmux: bool) -> None:
    if not sys.stdout.isatty():
        return
    # Delete all Kitty graphics placements + clear screen + cursor home
    if in_tmux:
        sys.stdout.write("\x1bPtmux;\x1b\x1b_Ga=d,d=A\x1b\x1b\\\x1b\\")
    else:
        sys.stdout.write("\x1b_Ga=d,d=A\x1b\\")
    sys.stdout.write("\x1b[2J\x1b[H")
    sys.stdout.flush()


def detect_pipeline_tools(renderer_pref: str) -> Tuple[Optional[str], Optional[str], Optional[str]]:
    d2_bin = shutil.which("d2")
    svg_bin = shutil.which("resvg") or shutil.which("rsvg-convert")
    if renderer_pref == "chafa":
        img_bin = shutil.which("chafa")
    elif renderer_pref == "kitten":
        img_bin = shutil.which("kitten")
    else:
        img_bin = shutil.which("chafa") or shutil.which("kitten")
    return d2_bin, svg_bin, img_bin


def missing_tools_message(d2_bin: Optional[str], svg_bin: Optional[str], img_bin: Optional[str]) -> str:
    missing: List[str] = []
    pkgs: List[str] = []
    if not d2_bin:
        missing.append("d2")
        pkgs.append("nixpkgs#d2")
    if not svg_bin:
        missing.append("resvg (or rsvg-convert)")
        pkgs.append("nixpkgs#resvg")
    if not img_bin:
        missing.append("chafa (or kitten)")
        pkgs.append("nixpkgs#chafa")

    lines = [
        f"Missing required rendering tool(s): {', '.join(missing)}",
        "",
        "On NixOS, run directly with:",
        f"  nix shell {' '.join(pkgs)} -c make diagram",
        "",
        "Or inspect the generated D2 source without extra tools:",
        "  python3 tools/live_diagram.py --emit d2",
    ]
    return "\n".join(lines)


def render_pipeline(
    d2_source: str,
    d2_bin: str,
    svg_bin: str,
    img_bin: str,
    geom: TermGeometry,
    layout: str,
    theme: int,
    tmp_dir: Path,
    in_tmux: bool,
    status_line: str,
) -> Optional[str]:
    """Run d2 -> SVG -> PNG -> Kitty terminal graphics. Returns error string on failure."""
    d2_path = tmp_dir / "diagram.d2"
    svg_path = tmp_dir / "diagram.svg"
    png_path = tmp_dir / "diagram.png"

    d2_path.write_text(d2_source, encoding="utf-8")

    # 1. D2 -> SVG
    res_d2 = subprocess.run(
        [d2_bin, f"--layout={layout}", f"--theme={theme}", "--pad=20", str(d2_path), str(svg_path)],
        capture_output=True,
        text=True,
    )
    if res_d2.returncode != 0:
        return f"d2 failed:\n{res_d2.stderr.strip() or res_d2.stdout.strip()}"

    # 2. Compute exact pixel width preserving aspect ratio inside available Ghostty/tmux area
    img_rows = max(4, geom.rows - 2)
    cell_h = geom.ypixel / max(1, geom.rows)
    avail_w = max(200, geom.xpixel - 16)
    avail_h = max(160, int(img_rows * cell_h) - 8)
    svg_w, svg_h = parse_svg_dimensions(svg_path)
    scale = min(avail_w / svg_w, avail_h / svg_h)
    target_w = max(200, int(svg_w * scale))

    # 3. SVG -> PNG
    svg_name = Path(svg_bin).name
    if svg_name == "resvg":
        cmd_svg = [svg_bin, "--width", str(target_w), str(svg_path), str(png_path)]
    else:
        cmd_svg = [svg_bin, "-w", str(target_w), str(svg_path), "-o", str(png_path)]

    res_svg = subprocess.run(cmd_svg, capture_output=True, text=True)
    if res_svg.returncode != 0:
        return f"{svg_name} failed:\n{res_svg.stderr.strip() or res_svg.stdout.strip()}"

    # 4. Display in Ghostty (standalone or tmux)
    clear_kitty_graphics(in_tmux)
    sys.stdout.write(status_line + "\n")
    sys.stdout.flush()

    img_name = Path(img_bin).name
    if img_name == "chafa":
        cmd_img = [
            img_bin,
            "-f", "kitty",
            f"--size={geom.cols}x{img_rows}",
            "--animate=off",
        ]
        if in_tmux:
            cmd_img.append("--passthrough=tmux")
        cmd_img.append(str(png_path))
    else:
        # kitten icat
        cmd_img = [
            img_bin,
            "icat",
            "--transfer-mode=memory",
            "--align=left",
            f"--place={geom.cols}x{img_rows}@0x1",
            str(png_path),
        ]

    res_img = subprocess.run(cmd_img)
    if res_img.returncode != 0:
        return f"{img_name} exited with status {res_img.returncode}"
    return None


# ---------------------------------------------------------------------------
# Watch Loop & Interactive Hotkeys
# ---------------------------------------------------------------------------

def repo_fingerprint(root: Path) -> Tuple[Tuple[str, int], ...]:
    items: List[Tuple[str, int]] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(
            d for d in dirnames if d not in IGNORE_DIRS and not d.startswith(".")
        )
        dp = Path(dirpath)
        for fn in sorted(filenames):
            if fn.startswith("."):
                continue
            fp = dp / fn
            if fp.suffix in IGNORE_EXTS:
                continue
            try:
                items.append((fp.relative_to(root).as_posix(), fp.stat().st_mtime_ns))
            except OSError:
                pass
    git_idx = root / ".git" / "index"
    if git_idx.exists():
        try:
            items.append((".git/index", git_idx.stat().st_mtime_ns))
        except OSError:
            pass
    return tuple(items)


def format_status_bar(
    snap: RepoSnapshot,
    view: str,
    direction_pref: str,
    eff_direction: str,
    show_clk: bool,
    in_tmux: bool,
    watch: bool,
    cols: int,
) -> str:
    ts = time.strftime("%H:%M:%S")
    env_tag = "ghostty+tmux" if in_tmux else "ghostty"
    dir_tag = f"auto→{eff_direction}" if direction_pref == "auto" else eff_direction
    dirty = f"git:{len(snap.git_status)}M" if snap.git_status else "git:clean"
    keys = "  [1]all [2]dirs [3]datapath [d]dir [c]clk [r]redraw [q]quit" if watch else ""
    clk_tag = " +clk" if show_clk else ""
    bar = (
        f"\x1b[1;36m{snap.root.name}\x1b[0m "
        f"core:\x1b[1;33m{snap.core or '-'}\x1b[0m "
        f"view:\x1b[1;32m{view}\x1b[0m{clk_tag} "
        f"dir:\x1b[35m{dir_tag}\x1b[0m "
        f"{dirty} "
        f"\x1b[2m({env_tag} {ts}){keys}\x1b[0m"
    )
    # Trim gently if pane is very narrow
    plain_len = len(re.sub(r"\x1b\[[0-9;]*m", "", bar))
    if plain_len > cols:
        bar = (
            f"\x1b[1;36m{snap.core or snap.root.name}\x1b[0m "
            f"[\x1b[1;32m{view}\x1b[0m|{eff_direction}] "
            f"\x1b[2m1/2/3 d c q {ts}\x1b[0m"
        )
    return bar


def poll_key(timeout: float) -> Optional[str]:
    if not sys.stdin.isatty():
        time.sleep(timeout)
        return None
    rlist, _, _ = select.select([sys.stdin], [], [], timeout)
    if rlist:
        try:
            return sys.stdin.read(1)
        except OSError:
            return None
    return None


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Realtime directory + SystemVerilog hierarchy/datapath block diagram for Ghostty."
    )
    parser.add_argument("--root", default=".", help="Project root directory (default: .)")
    parser.add_argument("--core", default=None, help="Active core directory (e.g. my.p0)")
    parser.add_argument(
        "--view", "-v",
        choices=["all", "dirs", "datapath"],
        default="all",
        help="Diagram view: all, dirs, or datapath (default: all)",
    )
    parser.add_argument(
        "--direction", "-d",
        choices=["auto", "right", "down"],
        default="auto",
        help="Layout direction: auto (by pane aspect ratio), right, or down (default: auto)",
    )
    parser.add_argument("--layout", choices=["elk", "dagre"], default="elk", help="D2 layout engine (default: elk)")
    parser.add_argument("--theme", type=int, default=200, help="D2 theme ID (default: 200 Dark Mauve)")
    parser.add_argument(
        "--renderer",
        choices=["auto", "chafa", "kitten"],
        default="auto",
        help="Terminal image renderer (default: auto)",
    )
    parser.add_argument("--watch", "-w", action="store_true", help="Live-update on file changes & resize")
    parser.add_argument("--interval", type=float, default=0.35, help="Poll interval in seconds (default: 0.35)")
    parser.add_argument("--show-clk", action="store_true", help="Include clk/rst_n edges in datapath view")
    parser.add_argument("--emit", choices=["d2"], default=None, help="Print raw D2 source to stdout and exit")
    parser.add_argument("--out", "-o", default=None, help="Write generated D2 source to file and exit (or update in watch)")
    args = parser.parse_args()

    root = Path(args.root).resolve()
    geom = get_term_geometry()

    # Raw D2 export mode (works without d2/resvg/chafa)
    if args.emit == "d2" or (args.out and not args.watch):
        snap = scan_repo(root, args.core, show_clk=args.show_clk)
        eff_dir = resolve_direction(args.direction, geom)
        d2_src = generate_d2(snap, args.view, eff_dir)
        if args.out:
            Path(args.out).write_text(d2_src, encoding="utf-8")
        else:
            sys.stdout.write(d2_src)
        return 0

    d2_bin, svg_bin, img_bin = detect_pipeline_tools(args.renderer)
    if not (d2_bin and svg_bin and img_bin):
        sys.stderr.write(missing_tools_message(d2_bin, svg_bin, img_bin) + "\n")
        return 1

    in_tmux = bool(os.environ.get("TMUX"))
    state = {
        "view": args.view,
        "direction": args.direction,
        "show_clk": args.show_clk,
        "resized": False,
        "force": True,
    }

    def handle_winch(_signum, _frame):
        state["resized"] = True

    if hasattr(signal, "SIGWINCH"):
        signal.signal(signal.SIGWINCH, handle_winch)

    with tempfile.TemporaryDirectory(prefix="cores_diagram_") as tmp_str:
        tmp_dir = Path(tmp_str)

        def render_once() -> None:
            g = get_term_geometry()
            eff_dir = resolve_direction(state["direction"], g)
            snap = scan_repo(root, args.core, show_clk=state["show_clk"])
            d2_src = generate_d2(snap, state["view"], eff_dir)
            if args.out:
                Path(args.out).write_text(d2_src, encoding="utf-8")
            status = format_status_bar(
                snap=snap,
                view=state["view"],
                direction_pref=state["direction"],
                eff_direction=eff_dir,
                show_clk=state["show_clk"],
                in_tmux=in_tmux,
                watch=args.watch,
                cols=g.cols,
            )
            err = render_pipeline(
                d2_source=d2_src,
                d2_bin=d2_bin,
                svg_bin=svg_bin,
                img_bin=img_bin,
                geom=g,
                layout=args.layout,
                theme=args.theme,
                tmp_dir=tmp_dir,
                in_tmux=in_tmux,
                status_line=status,
            )
            if err:
                clear_kitty_graphics(in_tmux)
                sys.stderr.write(status + "\n\x1b[31m" + err + "\x1b[0m\n")
                sys.stderr.flush()

        if not args.watch:
            render_once()
            return 0

        # Watch mode: cbreak stdin for instant view-switching hotkeys
        stdin_tty = sys.stdin.isatty()
        old_tty = None
        if stdin_tty:
            old_tty = termios.tcgetattr(sys.stdin.fileno())
            tty.setcbreak(sys.stdin.fileno())

        if sys.stdout.isatty():
            sys.stdout.write("\x1b[?25l")
            sys.stdout.flush()

        try:
            last_fp = None
            last_hot_count = -1
            while True:
                fp = repo_fingerprint(root)
                if state["force"] or state["resized"] or fp != last_fp:
                    state["force"] = False
                    state["resized"] = False
                    last_fp = fp
                    render_once()
                    last_hot_count = len(scan_repo(root, args.core, show_clk=state["show_clk"]).recent_files)
                elif last_hot_count > 0:
                    cur_hot = len(scan_repo(root, args.core, show_clk=state["show_clk"]).recent_files)
                    if cur_hot != last_hot_count:
                        last_hot_count = cur_hot
                        render_once()

                key = poll_key(max(0.1, args.interval))
                if key:
                    if key in ("q", "Q", "\x03"):
                        break
                    elif key == "1":
                        state["view"] = "all"
                        state["force"] = True
                    elif key == "2":
                        state["view"] = "dirs"
                        state["force"] = True
                    elif key == "3":
                        state["view"] = "datapath"
                        state["force"] = True
                    elif key in ("d", "D"):
                        order = ["auto", "right", "down"]
                        state["direction"] = order[(order.index(state["direction"]) + 1) % len(order)]
                        state["force"] = True
                    elif key in ("c", "C"):
                        state["show_clk"] = not state["show_clk"]
                        state["force"] = True
                    elif key in ("r", "R"):
                        state["force"] = True
        except KeyboardInterrupt:
            pass
        finally:
            if old_tty is not None:
                termios.tcsetattr(sys.stdin.fileno(), termios.TCSADRAIN, old_tty)
            if sys.stdout.isatty():
                sys.stdout.write("\x1b[?25h\n")
                sys.stdout.flush()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

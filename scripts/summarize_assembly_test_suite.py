#!/usr/bin/env python3
"""Summarize assembly benchmark runs without modifying pipeline outputs."""

from __future__ import annotations

import argparse
import csv
import hashlib
import html
import math
import re
from collections import defaultdict
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Tuple


NA = "NA"
TRACE_STATUS = {"COMPLETED", "FAILED", "ABORTED", "CACHED", "SUBMITTED", "RUNNING"}
STAGE_ORDER = {
    "flye": 10,
    "hifiasm_primary": 15,
    "purged": 20,
    "racon_round_1": 30,
    "racon_round_2": 31,
    "racon_round_3": 32,
    "racon": 40,
    "medaka": 50,
    "final_assembly": 90,
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Create read-only summaries for an assembly test-suite submission."
    )
    parser.add_argument("--project-dir", required=True, type=Path)
    parser.add_argument("--submission-tsv", required=True, type=Path)
    parser.add_argument("--genome-id")
    parser.add_argument("--output-dir", type=Path)
    return parser.parse_args()


def safe_text(value: object) -> str:
    if value is None:
        return NA
    text = str(value)
    return text if text != "" else NA


def read_tsv(path: Path) -> List[Dict[str, str]]:
    if not path.exists():
        return []
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def write_tsv(path: Path, fieldnames: Sequence[str], rows: Iterable[Dict[str, object]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({field: safe_text(row.get(field, NA)) for field in fieldnames})


def sha256_file(path: Path) -> str:
    if not path.exists() or not path.is_file():
        return NA
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fasta_stats(path: Path) -> Dict[str, object]:
    lengths: List[int] = []
    current = 0
    if not path.exists() or not path.is_file():
        return {}
    with path.open("rt", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if line.startswith(">"):
                if current:
                    lengths.append(current)
                current = 0
            else:
                current += len(line.strip())
    if current:
        lengths.append(current)
    if not lengths:
        return {"n_contigs": 0, "total_bp": 0, "largest_contig": 0, "n50": 0}
    total = sum(lengths)
    acc = 0
    n50 = 0
    for length in sorted(lengths, reverse=True):
        acc += length
        if acc >= total / 2:
            n50 = length
            break
    return {
        "n_contigs": len(lengths),
        "total_bp": total,
        "largest_contig": max(lengths),
        "n50": n50,
    }


def resolve_output_path(project_dir: Path, value: str) -> Optional[Path]:
    if not value or value == NA:
        return None
    path = Path(value)
    candidates = [path] if path.is_absolute() else [project_dir / path, path]
    for candidate in candidates:
        if candidate.exists():
            return candidate
    return candidates[0]


def infer_genome_id(submission_rows: Sequence[Dict[str, str]], explicit: Optional[str]) -> str:
    if explicit:
        return explicit
    for row in submission_rows:
        run_tag = row.get("run_tag", "")
        match = re.match(r"(.+?)_(?:readqc|medaka|racon|purged|hifiasm)", run_tag)
        if match:
            return match.group(1)
    return NA


def default_output_dir(project_dir: Path, submission_tsv: Path) -> Path:
    stem = submission_tsv.stem
    return project_dir / f"{stem}_summary"


def parse_trace(trace_path: Path, treatment: str, run_tag: str, job_id: str) -> List[Dict[str, str]]:
    if not trace_path.exists():
        return [{
            "treatment": treatment,
            "run_tag": run_tag,
            "job_id": job_id,
            "process": NA,
            "task_id": NA,
            "status": "MISSING",
            "duration": NA,
            "peak_rss": NA,
            "trace_path": str(trace_path),
        }]
    rows = read_tsv(trace_path)
    if not rows:
        return [{
            "treatment": treatment,
            "run_tag": run_tag,
            "job_id": job_id,
            "process": NA,
            "task_id": NA,
            "status": "MISSING",
            "duration": NA,
            "peak_rss": NA,
            "trace_path": str(trace_path),
        }]
    out = []
    for row in rows:
        status = first_present(row, ["status"], NA).upper()
        if status not in TRACE_STATUS:
            status = safe_text(first_present(row, ["status"], NA)).upper()
        out.append({
            "treatment": treatment,
            "run_tag": run_tag,
            "job_id": job_id,
            "process": first_present(row, ["process", "name"], NA),
            "task_id": first_present(row, ["task_id", "task_id"], NA),
            "status": status,
            "duration": first_present(row, ["realtime", "duration", "time"], NA),
            "peak_rss": first_present(row, ["peak_rss", "rss", "peak_vmem"], NA),
            "trace_path": str(trace_path),
        })
    return out


def first_present(row: Dict[str, str], names: Sequence[str], default: str = NA) -> str:
    for name in names:
        value = row.get(name)
        if value not in (None, ""):
            return value
    return default


def run_status(trace_rows: Sequence[Dict[str, str]]) -> str:
    statuses = {row.get("status", NA).upper() for row in trace_rows}
    if "FAILED" in statuses:
        return "FAILED"
    if "ABORTED" in statuses:
        return "ABORTED"
    if statuses == {"MISSING"}:
        return "MISSING"
    if statuses and statuses.issubset({"COMPLETED", "CACHED"}):
        return "COMPLETED"
    return "INCOMPLETE"


def load_stage_metrics(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, Dict[str, str]]:
    root = project_dir / "results" / run_tag / genome_id
    by_stage: Dict[str, Dict[str, str]] = {}
    if not root.exists():
        return by_stage
    for path in root.rglob("*.tsv"):
        name = path.name.lower()
        if "assembly" not in name or "stat" not in name:
            continue
        for row in read_tsv(path):
            stage = first_present(row, ["stage", "sample", "assembly_name"], "")
            if stage:
                by_stage[stage] = {**by_stage.get(stage, {}), **row, "_stage_qc_path": str(path)}
    return by_stage


def load_mapping_metrics(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, str]:
    root = project_dir / "results" / run_tag / genome_id
    if not root.exists():
        return {}
    preferred = []
    for path in root.rglob("*.tsv"):
        name = path.name.lower()
        if "mapping" in name and ("read" in name or "final" in name):
            preferred.append(path)
    for path in sorted(preferred, key=lambda p: ("final" not in p.name.lower(), len(p.parts), str(p))):
        rows = read_tsv(path)
        if rows:
            return {**rows[0], "_mapping_qc_path": str(path)}
    return {}


def load_artifact_hashes(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, str]:
    root = project_dir / "results" / run_tag / genome_id
    hashes: Dict[str, str] = {}
    if not root.exists():
        return hashes
    for manifest in root.rglob("*.artifacts.tsv"):
        for row in read_tsv(manifest):
            rel = first_present(row, ["relative_path", "artifact"], "")
            digest = first_present(row, ["SHA256", "sha256"], "")
            if rel and digest:
                hashes[rel] = digest
    return hashes


def candidate_label(stage: str, is_final: str) -> str:
    if is_final.lower() == "true":
        return "final"
    labels = {
        "flye": "raw_flye",
        "purged": "purged_flye",
        "hifiasm_primary": "hifiasm_ont",
    }
    return labels.get(stage, stage)


def stage_sort_key(row: Dict[str, object]) -> Tuple[int, str, str]:
    stage = str(row.get("stage", ""))
    if stage.startswith("racon_round_"):
        try:
            return (30 + int(stage.rsplit("_", 1)[1]), stage, str(row.get("treatment", "")))
        except ValueError:
            pass
    return (STAGE_ORDER.get(stage, 500), stage, str(row.get("treatment", "")))


def summarize_candidates(project_dir: Path, submission_rows: Sequence[Dict[str, str]], genome_id: str) -> List[Dict[str, object]]:
    candidates: List[Dict[str, object]] = []
    for submitted in submission_rows:
        treatment = submitted["treatment"]
        run_tag = submitted["run_tag"]
        manifest = project_dir / "manifests" / "runs" / run_tag / "assembly_outputs.tsv"
        stage_metrics = load_stage_metrics(project_dir, run_tag, genome_id)
        mapping_metrics = load_mapping_metrics(project_dir, run_tag, genome_id)
        artifact_hashes = load_artifact_hashes(project_dir, run_tag, genome_id)
        rows = read_tsv(manifest)
        if not rows:
            candidates.append(missing_candidate(treatment, run_tag, submitted["job_id"], genome_id, manifest))
            continue
        for row in rows:
            if genome_id != NA and row.get("genome_id") not in ("", genome_id):
                continue
            stage = row.get("stage", NA)
            fasta_path = resolve_output_path(project_dir, row.get("fasta_path", ""))
            stats = dict(stage_metrics.get(stage, {}))
            if fasta_path and fasta_path.exists() and not all(k in stats for k in ("n_contigs", "total_bp", "n50")):
                stats.update({k: str(v) for k, v in fasta_stats(fasta_path).items()})
            digest = row.get("sha256") or (sha256_file(fasta_path) if fasta_path else NA)
            artifact_sha = artifact_hashes.get(Path(row.get("fasta_path", "")).name, NA)
            candidates.append({
                "treatment": treatment,
                "run_tag": run_tag,
                "job_id": submitted["job_id"],
                "genome_id": row.get("genome_id", genome_id),
                "candidate_label": candidate_label(stage, row.get("is_final", "")),
                "stage": stage,
                "assembler": row.get("assembler", NA),
                "polish_strategy": row.get("polish_strategy", NA),
                "is_final": row.get("is_final", NA),
                "fasta_path": row.get("fasta_path", NA),
                "size_bytes": row.get("size_bytes", NA),
                "assembly_bp": first_present(stats, ["total_bp", "size_bytes"], row.get("size_bytes", NA)),
                "n_contigs": first_present(stats, ["n_contigs", "contigs"], NA),
                "n50": first_present(stats, ["n50", "N50"], NA),
                "largest_contig": first_present(stats, ["largest_contig"], NA),
                "mapping_rate_percent": first_present(mapping_metrics, ["mapping_rate_percent"], NA) if row.get("is_final", "").lower() == "true" else NA,
                "aligned_query_bases_percent_of_input": first_present(mapping_metrics, ["aligned_query_bases_percent_of_input"], NA) if row.get("is_final", "").lower() == "true" else NA,
                "aligned_query_bases_per_assembly_bp": first_present(mapping_metrics, ["aligned_query_bases_per_assembly_bp"], NA) if row.get("is_final", "").lower() == "true" else NA,
                "mean_mapq_primary": first_present(mapping_metrics, ["mean_mapq_primary"], NA) if row.get("is_final", "").lower() == "true" else NA,
                "sha256": digest or NA,
                "artifact_sha256": artifact_sha,
                "source_manifest": str(manifest),
                "stage_qc_path": stats.get("_stage_qc_path", NA),
                "mapping_qc_path": mapping_metrics.get("_mapping_qc_path", NA) if row.get("is_final", "").lower() == "true" else NA,
                "status": "AVAILABLE",
                "duplicate_group": NA,
                "duplicate_count": NA,
            })
    assign_duplicate_groups(candidates)
    return sorted(candidates, key=lambda r: (str(r.get("genome_id", "")), stage_sort_key(r), str(r.get("run_tag", ""))))


def missing_candidate(treatment: str, run_tag: str, job_id: str, genome_id: str, manifest: Path) -> Dict[str, object]:
    return {
        "treatment": treatment,
        "run_tag": run_tag,
        "job_id": job_id,
        "genome_id": genome_id,
        "candidate_label": NA,
        "stage": NA,
        "assembler": NA,
        "polish_strategy": NA,
        "is_final": NA,
        "fasta_path": NA,
        "size_bytes": NA,
        "assembly_bp": NA,
        "n_contigs": NA,
        "n50": NA,
        "largest_contig": NA,
        "mapping_rate_percent": NA,
        "aligned_query_bases_percent_of_input": NA,
        "aligned_query_bases_per_assembly_bp": NA,
        "mean_mapq_primary": NA,
        "sha256": NA,
        "artifact_sha256": NA,
        "source_manifest": str(manifest),
        "stage_qc_path": NA,
        "mapping_qc_path": NA,
        "status": "MISSING_ASSEMBLY_MANIFEST",
        "duplicate_group": NA,
        "duplicate_count": NA,
    }


def assign_duplicate_groups(candidates: List[Dict[str, object]]) -> None:
    by_hash: Dict[str, List[Dict[str, object]]] = defaultdict(list)
    for row in candidates:
        digest = str(row.get("sha256", NA))
        if digest != NA:
            by_hash[digest].append(row)
    group_id = 1
    for digest in sorted(by_hash):
        rows = by_hash[digest]
        if len(rows) < 2:
            continue
        name = f"dup_{group_id}"
        group_id += 1
        for row in rows:
            row["duplicate_group"] = name
            row["duplicate_count"] = len(rows)


def summarize_purge_dups(project_dir: Path, submission_rows: Sequence[Dict[str, str]], genome_id: str) -> List[Dict[str, object]]:
    rows: List[Dict[str, object]] = []
    for submitted in submission_rows:
        treatment = submitted["treatment"]
        run_tag = submitted["run_tag"]
        root = project_dir / "results" / run_tag / genome_id
        purge_dirs = []
        if root.exists():
            purge_dirs = sorted([p for p in root.rglob("*purge*") if p.is_dir()], key=lambda p: (len(p.parts), str(p)))
        purge_dir = purge_dirs[0] if purge_dirs else root / "03_purge_dups"
        files = {name: first_existing(purge_dir, name) for name in ("purged.fa", "hap.fa", "cutoffs", "dups.bed")}
        purged_bp = fasta_stats(files["purged.fa"]).get("total_bp", NA) if files["purged.fa"] else NA
        hap_bp = fasta_stats(files["hap.fa"]).get("total_bp", NA) if files["hap.fa"] else NA
        raw_bp = raw_flye_bp(project_dir, run_tag, genome_id)
        bp_removed = calc_removed(raw_bp, purged_bp)
        rows.append({
            "treatment": treatment,
            "run_tag": run_tag,
            "job_id": submitted["job_id"],
            "genome_id": genome_id,
            "purge_dir": str(purge_dir),
            "purged_fa": str(files["purged.fa"]) if files["purged.fa"] else NA,
            "hap_fa": str(files["hap.fa"]) if files["hap.fa"] else NA,
            "cutoffs": str(files["cutoffs"]) if files["cutoffs"] else NA,
            "dups_bed": str(files["dups.bed"]) if files["dups.bed"] else NA,
            "raw_flye_bp": raw_bp,
            "purged_bp": purged_bp,
            "hap_bp": hap_bp,
            "bp_removed": bp_removed,
            "percent_removed": percent_removed(raw_bp, bp_removed),
            "purged_sha256": sha256_file(files["purged.fa"]) if files["purged.fa"] else NA,
            "hap_sha256": sha256_file(files["hap.fa"]) if files["hap.fa"] else NA,
            "status": "AVAILABLE" if files["purged.fa"] else "MISSING_PURGE_OUTPUT",
        })
    return rows


def first_existing(root: Path, name: str) -> Optional[Path]:
    direct = root / name
    if direct.exists():
        return direct
    if root.exists():
        matches = sorted([p for p in root.rglob(name) if p.is_file()], key=lambda p: (len(p.parts), str(p)))
        if matches:
            return matches[0]
    return None


def raw_flye_bp(project_dir: Path, run_tag: str, genome_id: str) -> object:
    manifest = project_dir / "manifests" / "runs" / run_tag / "assembly_outputs.tsv"
    for row in read_tsv(manifest):
        if row.get("genome_id") == genome_id and row.get("stage") == "flye":
            return row.get("size_bytes", NA)
    fasta = project_dir / "results" / run_tag / genome_id / "02_assembly_flye" / "assembly.fasta"
    return fasta_stats(fasta).get("total_bp", NA)


def to_float(value: object) -> Optional[float]:
    try:
        if value in (None, "", NA):
            return None
        return float(str(value).replace(",", ""))
    except ValueError:
        return None


def calc_removed(raw_bp: object, purged_bp: object) -> object:
    raw = to_float(raw_bp)
    purged = to_float(purged_bp)
    if raw is None or purged is None:
        return NA
    return int(raw - purged)


def percent_removed(raw_bp: object, removed_bp: object) -> object:
    raw = to_float(raw_bp)
    removed = to_float(removed_bp)
    if raw is None or removed is None or raw == 0:
        return NA
    return f"{removed / raw * 100:.4f}"


def final_candidates(candidates: Sequence[Dict[str, object]]) -> List[Dict[str, object]]:
    finals = [row for row in candidates if str(row.get("is_final", "")).lower() == "true"]
    if finals:
        return finals
    return [row for row in candidates if row.get("status") == "AVAILABLE"]


def write_svg_bar(path: Path, title: str, rows: Sequence[Dict[str, object]], metric: str, scale: float = 1.0, unit: str = "") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = []
    for row in rows:
        value = to_float(row.get(metric))
        if value is not None:
            data.append((str(row.get("treatment", NA)), value / scale))
    width = 860
    bar_h = 26
    gap = 12
    left = 230
    top = 55
    height = max(140, top + len(data) * (bar_h + gap) + 40)
    max_v = max([v for _, v in data], default=1.0)
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<style>text{font-family:Arial,sans-serif;font-size:13px}.title{font-size:18px;font-weight:bold}.axis{stroke:#555}.bar{fill:#4c78a8}.label{fill:#222}.value{fill:#222}</style>',
        f'<text class="title" x="20" y="28">{html.escape(title)}</text>',
    ]
    if not data:
        parts.append('<text class="label" x="20" y="75">No available data</text>')
    for i, (label, value) in enumerate(data):
        y = top + i * (bar_h + gap)
        bar_w = 1 if max_v <= 0 else max(1, int((width - left - 90) * value / max_v))
        parts.append(f'<text class="label" x="20" y="{y + 18}">{html.escape(label)}</text>')
        parts.append(f'<rect class="bar" x="{left}" y="{y}" width="{bar_w}" height="{bar_h}"/>')
        parts.append(f'<text class="value" x="{left + bar_w + 8}" y="{y + 18}">{format_number(value)}{html.escape(unit)}</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts) + "\n", encoding="utf-8", newline="\n")


def format_number(value: float) -> str:
    if math.isclose(value, round(value)):
        return str(int(round(value)))
    return f"{value:.3f}".rstrip("0").rstrip(".")


def best_by_metric(rows: Sequence[Dict[str, object]], metric: str, high: bool = True) -> str:
    scored = []
    for row in rows:
        value = to_float(row.get(metric))
        if value is not None:
            scored.append((value, str(row.get("treatment", NA)), str(row.get("stage", NA))))
    if not scored:
        return f"{metric}: NA"
    value, treatment, stage = sorted(scored, reverse=high)[0]
    return f"{metric}: {treatment} ({stage}) at {format_number(value)}"


def markdown_table(headers: Sequence[str], rows: Sequence[Sequence[object]]) -> str:
    out = ["| " + " | ".join(headers) + " |", "| " + " | ".join(["---"] * len(headers)) + " |"]
    for row in rows:
        out.append("| " + " | ".join(html.escape(safe_text(v)) for v in row) + " |")
    return "\n".join(out)


def write_markdown(path: Path, submission_rows: Sequence[Dict[str, str]], trace_rows: Sequence[Dict[str, str]], candidates: Sequence[Dict[str, object]], purge_rows: Sequence[Dict[str, object]]) -> None:
    final_rows = final_candidates(candidates)
    status_by_run = {}
    for row in trace_rows:
        status_by_run.setdefault(row["run_tag"], []).append(row)
    run_table = []
    for row in submission_rows:
        traces = status_by_run.get(row["run_tag"], [])
        run_table.append([row["treatment"], row["run_tag"], row["job_id"], run_status(traces)])
    metric_leaders = [
        best_by_metric(final_rows, "assembly_bp", high=True),
        best_by_metric(final_rows, "n50", high=True),
        best_by_metric(final_rows, "n_contigs", high=False),
        best_by_metric(final_rows, "mapping_rate_percent", high=True),
        best_by_metric(final_rows, "aligned_query_bases_percent_of_input", high=True),
    ]
    duplicate_rows = [
        [r["duplicate_group"], r["sha256"], r["treatment"], r["run_tag"], r["stage"]]
        for r in candidates if r.get("duplicate_group") != NA
    ]
    missing = [r for r in candidates if str(r.get("status", "")).startswith("MISSING") or any(r.get(k) == NA for k in ("assembly_bp", "n50", "mapping_rate_percent"))]
    lines = [
        "# Assembly Test Summary",
        "",
        "This report summarizes discovered outputs only; it does not declare a biologically preferred winner.",
        "",
        "## 1. Run Completion Status",
        markdown_table(["treatment", "run_tag", "job_id", "status"], run_table),
        "",
        "## 2. Assembly Statistics",
        markdown_table(["treatment", "candidate", "stage", "assembly_bp", "n_contigs", "n50", "sha256"], [
            [r["treatment"], r["candidate_label"], r["stage"], r["assembly_bp"], r["n_contigs"], r["n50"], r["sha256"]]
            for r in candidates if r.get("status") == "AVAILABLE"
        ]),
        "",
        "## 3. Polishing Comparison",
        markdown_table(["treatment", "final_stage", "polish_strategy", "assembly_bp", "n50"], [
            [r["treatment"], r["stage"], r["polish_strategy"], r["assembly_bp"], r["n50"]]
            for r in final_rows
        ]),
        "",
        "## 4. purge_dups Effect",
        markdown_table(["treatment", "raw_flye_bp", "purged_bp", "hap_bp", "bp_removed", "percent_removed", "status"], [
            [r["treatment"], r["raw_flye_bp"], r["purged_bp"], r["hap_bp"], r["bp_removed"], r["percent_removed"], r["status"]]
            for r in purge_rows
        ]),
        "",
        "## 5. Read-Mapping Comparison",
        markdown_table(["treatment", "mapping_rate_percent", "aligned_query_bases_percent_of_input", "aligned_query_bases_per_assembly_bp"], [
            [r["treatment"], r["mapping_rate_percent"], r["aligned_query_bases_percent_of_input"], r["aligned_query_bases_per_assembly_bp"]]
            for r in final_rows
        ]),
        "",
        "## 6. hifiasm Comparison When Available",
        markdown_table(["treatment", "stage", "assembly_bp", "n_contigs", "n50", "sha256"], [
            [r["treatment"], r["stage"], r["assembly_bp"], r["n_contigs"], r["n50"], r["sha256"]]
            for r in candidates if r.get("stage") == "hifiasm_primary"
        ]) if any(r.get("stage") == "hifiasm_primary" for r in candidates) else "No hifiasm-ONT candidate was discovered.",
        "",
        "## 7. Duplicated/Identical Candidates",
        markdown_table(["duplicate_group", "sha256", "treatment", "run_tag", "stage"], duplicate_rows) if duplicate_rows else "No duplicate SHA256 groups were discovered.",
        "",
        "## 8. Missing Metrics Or Incomplete Runs",
        markdown_table(["treatment", "run_tag", "stage", "status", "source_manifest", "stage_qc_path", "mapping_qc_path"], [
            [r["treatment"], r["run_tag"], r["stage"], r["status"], r["source_manifest"], r["stage_qc_path"], r["mapping_qc_path"]]
            for r in missing
        ]) if missing else "No missing candidate metrics were detected.",
        "",
        "## 9. Metric Leaders",
        "\n".join(f"- {item}" for item in metric_leaders),
        "",
    ]
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def main() -> int:
    args = parse_args()
    project_dir = args.project_dir.resolve()
    submission_tsv = args.submission_tsv.resolve()
    output_dir = (args.output_dir or default_output_dir(project_dir, submission_tsv)).resolve()
    submission_rows = read_tsv(submission_tsv)
    required = {"treatment", "run_tag", "job_id"}
    if not submission_rows:
        raise SystemExit(f"No submission rows found in {submission_tsv}")
    if not required.issubset(submission_rows[0]):
        raise SystemExit(f"Submission TSV must contain columns: {', '.join(sorted(required))}")
    genome_id = infer_genome_id(submission_rows, args.genome_id)

    trace_rows: List[Dict[str, str]] = []
    for row in submission_rows:
        trace_rows.extend(parse_trace(
            project_dir / "runs" / row["run_tag"] / "trace.txt",
            row["treatment"],
            row["run_tag"],
            row["job_id"],
        ))
    candidates = summarize_candidates(project_dir, submission_rows, genome_id)
    purge_rows = summarize_purge_dups(project_dir, submission_rows, genome_id)

    candidate_fields = [
        "treatment", "run_tag", "job_id", "genome_id", "candidate_label", "stage",
        "assembler", "polish_strategy", "is_final", "fasta_path", "size_bytes",
        "assembly_bp", "n_contigs", "n50", "largest_contig", "mapping_rate_percent",
        "aligned_query_bases_percent_of_input", "aligned_query_bases_per_assembly_bp",
        "mean_mapq_primary", "sha256", "artifact_sha256", "duplicate_group",
        "duplicate_count", "status", "source_manifest", "stage_qc_path", "mapping_qc_path",
    ]
    process_fields = ["treatment", "run_tag", "job_id", "process", "task_id", "status", "duration", "peak_rss", "trace_path"]
    purge_fields = [
        "treatment", "run_tag", "job_id", "genome_id", "purge_dir", "purged_fa",
        "hap_fa", "cutoffs", "dups_bed", "raw_flye_bp", "purged_bp", "hap_bp",
        "bp_removed", "percent_removed", "purged_sha256", "hap_sha256", "status",
    ]
    write_tsv(output_dir / "assembly_candidate_summary.tsv", candidate_fields, candidates)
    write_tsv(output_dir / "process_status_summary.tsv", process_fields, trace_rows)
    write_tsv(output_dir / "purge_dups_summary.tsv", purge_fields, purge_rows)
    final_rows = final_candidates(candidates)
    figures = output_dir / "figures"
    write_svg_bar(figures / "assembly_size.svg", "Final assembly size", final_rows, "assembly_bp", scale=1_000_000.0, unit=" Mb")
    write_svg_bar(figures / "n50.svg", "Final assembly N50", final_rows, "n50")
    write_svg_bar(figures / "contig_count.svg", "Final contig count", final_rows, "n_contigs")
    write_svg_bar(figures / "mapping_rate.svg", "Final read mapping rate", final_rows, "mapping_rate_percent", unit="%")
    write_svg_bar(figures / "aligned_read_bases.svg", "Aligned read bases", final_rows, "aligned_query_bases_percent_of_input", unit="%")
    write_markdown(output_dir / "assembly_test_summary.md", submission_rows, trace_rows, candidates, purge_rows)
    print(f"Wrote summary to {output_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

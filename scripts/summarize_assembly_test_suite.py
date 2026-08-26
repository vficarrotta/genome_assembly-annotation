#!/usr/bin/env python3
"""Summarize assembly benchmark runs without modifying pipeline outputs.

The script is intentionally standard-library only. It converts the large, run-scoped
Nextflow/assembly outputs into small TSVs that can be copied off-cluster and consumed
by an RMarkdown reporting layer.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import hashlib
import html
import math
import re
from collections import defaultdict
from pathlib import Path
from typing import Dict, Iterable, Iterator, List, Optional, Sequence, Tuple


NA = "NA"
TRACE_STATUS = {"COMPLETED", "FAILED", "ABORTED", "CACHED", "SUBMITTED", "RUNNING"}
STAGE_ORDER = {
    "flye": 10,
    "hifiasm_primary": 15,
    "purged": 20,
    "racon_round_1": 31,
    "racon_round_2": 32,
    "racon_round_3": 33,
    "racon": 40,
    "medaka": 50,
    "final_assembly": 90,
}
MAPPING_KEYS = (
    "mapping_rate_percent",
    "aligned_query_bases_percent_of_input",
    "aligned_query_bases_per_assembly_bp",
    "mean_mapq_primary",
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Create read-only summaries for an assembly test-suite submission."
    )
    parser.add_argument("--project-dir", required=True, type=Path)
    parser.add_argument("--submission-tsv", required=True, type=Path)
    parser.add_argument("--genome-id")
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument(
        "--require-run-tag",
        action="append",
        default=[],
        help=(
            "Fail before summarization unless this run_tag is present in the "
            "submission TSV. May be supplied more than once."
        ),
    )
    parser.add_argument(
        "--require-treatment",
        action="append",
        default=[],
        help=(
            "Fail before summarization unless this treatment is present in the "
            "submission TSV. May be supplied more than once."
        ),
    )
    return parser.parse_args()


def safe_text(value: object) -> str:
    if value is None:
        return NA
    text = str(value)
    return text if text != "" else NA


def _noncomment_lines(handle: Iterable[str]) -> Iterator[str]:
    """Yield TSV content while ignoring blank/comment metadata lines.

    Some MultiQC-oriented TSVs prepend lines beginning with '#'.  csv.DictReader
    must see the actual tabular header first, so those metadata lines are skipped.
    """
    for line in handle:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        yield line


def read_tsv(path: Path) -> List[Dict[str, str]]:
    if not path.exists() or not path.is_file():
        return []
    with path.open(newline="", encoding="utf-8", errors="replace") as handle:
        reader = csv.DictReader(_noncomment_lines(handle), delimiter="\t")
        if not reader.fieldnames:
            return []
        return [dict(row) for row in reader]


SUBMISSION_FIELDS = ("treatment", "run_tag", "job_id")


def validate_submission_rows(
    submission_rows: Sequence[Dict[str, str]],
    submission_tsv: Path,
) -> None:
    """Validate every submission row, not only the first row/header.

    A malformed appended line (for example spaces instead of tabs) can otherwise
    leave run_tag/job_id empty.  Failing here makes the problem explicit before
    any existing summary directory is overwritten.
    """
    if not submission_rows:
        raise SystemExit(f"No submission rows found in {submission_tsv}")

    header = set(submission_rows[0])
    missing_header = [field for field in SUBMISSION_FIELDS if field not in header]
    if missing_header:
        raise SystemExit(
            "Submission TSV is missing required columns: "
            + ", ".join(missing_header)
            + f". File: {submission_tsv}"
        )

    seen_run_tags: Dict[str, int] = {}
    for row_no, row in enumerate(submission_rows, start=2):
        missing_values = [
            field
            for field in SUBMISSION_FIELDS
            if row.get(field) is None or not str(row.get(field, "")).strip()
        ]
        if missing_values:
            raise SystemExit(
                f"Malformed submission row at {submission_tsv}:{row_no}: "
                f"missing/empty {', '.join(missing_values)}. "
                "The submission file must be tab-delimited. "
                "Inspect with: cat -A " + str(submission_tsv)
            )

        for field in SUBMISSION_FIELDS:
            row[field] = str(row[field]).strip()

        run_tag = row["run_tag"]
        if run_tag in seen_run_tags:
            raise SystemExit(
                f"Duplicate run_tag in submission TSV: {run_tag!r} at rows "
                f"{seen_run_tags[run_tag]} and {row_no}."
            )
        seen_run_tags[run_tag] = row_no


def report_loaded_submission_rows(
    submission_rows: Sequence[Dict[str, str]],
    submission_tsv: Path,
) -> None:
    """Print the exact run set that will be summarized."""
    print(f"Loaded {len(submission_rows)} submission rows from {submission_tsv}")
    for idx, row in enumerate(submission_rows, start=1):
        print(
            f"  [{idx}] treatment={row['treatment']} "
            f"run_tag={row['run_tag']} job_id={row['job_id']}"
        )


def require_submission_members(
    submission_rows: Sequence[Dict[str, str]],
    required_run_tags: Sequence[str],
    required_treatments: Sequence[str],
) -> None:
    """Fail loudly when a caller expects a run/treatment that was not loaded."""
    run_tags = {row["run_tag"] for row in submission_rows}
    treatments = {row["treatment"] for row in submission_rows}

    missing_run_tags = [tag for tag in required_run_tags if tag not in run_tags]
    missing_treatments = [name for name in required_treatments if name not in treatments]
    problems: List[str] = []
    if missing_run_tags:
        problems.append("missing required run_tag(s): " + ", ".join(missing_run_tags))
    if missing_treatments:
        problems.append("missing required treatment(s): " + ", ".join(missing_treatments))
    if problems:
        raise SystemExit("Submission validation failed: " + "; ".join(problems))


def write_tsv(path: Path, fieldnames: Sequence[str], rows: Iterable[Dict[str, object]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({field: safe_text(row.get(field, NA)) for field in fieldnames})


def open_text_auto(path: Path):
    if path.suffix.lower() == ".gz":
        return gzip.open(path, "rt", encoding="utf-8", errors="replace")
    return path.open("rt", encoding="utf-8", errors="replace")


def sha256_file(path: Path) -> str:
    if not path.exists() or not path.is_file():
        return NA
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def fasta_records(path: Path) -> List[Tuple[str, int]]:
    """Return (sequence_id, length_bp) records from FASTA/FASTA.GZ."""
    if not path.exists() or not path.is_file():
        return []
    records: List[Tuple[str, int]] = []
    seq_id: Optional[str] = None
    current = 0
    with open_text_auto(path) as handle:
        for raw in handle:
            line = raw.rstrip("\r\n")
            if not line:
                continue
            if line.startswith(">"):
                if seq_id is not None:
                    records.append((seq_id, current))
                header = line[1:].strip()
                seq_id = header.split()[0] if header else f"sequence_{len(records) + 1}"
                current = 0
            elif seq_id is not None:
                current += len("".join(line.split()))
    if seq_id is not None:
        records.append((seq_id, current))
    return records


def fasta_stats(path: Path) -> Dict[str, object]:
    """Compute biological assembly statistics from sequence content, never file bytes."""
    if not path.exists() or not path.is_file():
        return {}

    lengths: List[int] = []
    current = 0
    gc = 0
    n_bases = 0
    total = 0
    seen_header = False

    with open_text_auto(path) as handle:
        for raw in handle:
            line = raw.strip()
            if not line:
                continue
            if line.startswith(">"):
                if seen_header:
                    lengths.append(current)
                current = 0
                seen_header = True
                continue
            if not seen_header:
                continue
            seq = "".join(line.split()).upper()
            length = len(seq)
            current += length
            total += length
            gc += seq.count("G") + seq.count("C")
            n_bases += seq.count("N")

    if seen_header:
        lengths.append(current)

    if not lengths:
        return {
            "n_contigs": 0,
            "total_bp": 0,
            "largest_contig": 0,
            "n50": 0,
            "gc_percent": NA,
            "n_percent": NA,
        }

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
        "gc_percent": f"{gc / total * 100:.6f}" if total else NA,
        "n_percent": f"{n_bases / total * 100:.6f}" if total else NA,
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


FASTA_EXTENSIONS = (".fa", ".fasta", ".fna", ".fa.gz", ".fasta.gz", ".fna.gz")


def is_fasta_path(path: Path) -> bool:
    """Return True for common FASTA/FASTA.GZ filenames."""
    name = path.name.lower()
    return any(name.endswith(ext) for ext in FASTA_EXTENSIONS)


def retained_fasta_paths(project_dir: Path, run_tag: str, genome_id: str) -> List[Path]:
    """List durable retained assembly-stage FASTAs for one run."""
    root = project_dir / "results" / run_tag / genome_id / "assembly_stages"
    if not root.exists():
        return []
    return sorted(
        [path for path in root.rglob("*") if path.is_file() and is_fasta_path(path)],
        key=lambda path: (len(path.parts), str(path)),
    )


def cached_sha256(path: Path, hash_cache: Dict[str, str]) -> str:
    """Hash a file once per summarizer invocation."""
    key = str(path.resolve())
    if key not in hash_cache:
        hash_cache[key] = sha256_file(path)
    return hash_cache[key]


def stage_retained_candidates(
    project_dir: Path,
    run_tag: str,
    genome_id: str,
    stage: str,
) -> List[Path]:
    """Return conservative stage-specific retained FASTA candidates.

    This is only a fallback after an authoritative SHA256 lookup fails.
    Ambiguous candidate sets are intentionally left unresolved.
    """
    root = project_dir / "results" / run_tag / genome_id / "assembly_stages"
    stage_dirs = {
        "flye": ("01_flye",),
        "hifiasm_primary": ("01b_hifiasm_ont",),
        "purged": ("02_purge_dups",),
        "racon": ("03_racon",),
        "medaka": ("04_medaka",),
    }

    if stage.startswith("racon_round_"):
        round_no = stage.rsplit("_", 1)[-1]
        racon_root = root / "03_racon"
        if not racon_root.exists():
            return []
        matches = [
            path
            for path in racon_root.rglob("*")
            if path.is_file()
            and is_fasta_path(path)
            and re.search(rf"(?:round[_-]?{re.escape(round_no)}|racon[_-]?{re.escape(round_no)})", path.name.lower())
        ]
        return sorted(matches, key=lambda path: (len(path.parts), str(path)))

    dirs = stage_dirs.get(stage, ())
    matches: List[Path] = []
    for dirname in dirs:
        stage_root = root / dirname
        if not stage_root.exists():
            continue
        matches.extend(
            path for path in stage_root.rglob("*")
            if path.is_file() and is_fasta_path(path)
        )
    return sorted(set(matches), key=lambda path: (len(path.parts), str(path)))


def resolve_candidate_fasta(
    project_dir: Path,
    run_tag: str,
    genome_id: str,
    manifest_fasta_value: str,
    authoritative_sha256: str,
    stage: str,
    hash_cache: Dict[str, str],
    retained_cache: Dict[Tuple[str, str], List[Path]],
) -> Tuple[Optional[Path], str]:
    """Resolve a candidate FASTA without guessing across biological stages.

    Resolution order:
      1. existing manifest path;
      2. exact SHA256 match within durable assembly_stages evidence;
      3. unique conservative stage-aware retained-evidence match;
      4. unresolved.

    SHA256 matching is authoritative when the manifest supplies a digest.
    """
    manifest_path = resolve_output_path(project_dir, manifest_fasta_value)
    if manifest_path and manifest_path.exists() and manifest_path.is_file():
        return manifest_path, "manifest_path"

    cache_key = (run_tag, genome_id)
    retained = retained_cache.setdefault(
        cache_key,
        retained_fasta_paths(project_dir, run_tag, genome_id),
    )

    digest = authoritative_sha256
    if digest not in ("", NA):
        matches = [
            path for path in retained
            if cached_sha256(path, hash_cache) == digest
        ]
        if matches:
            # Multiple paths with identical SHA256 are biologically identical.
            # Choose deterministically while recording that SHA resolution was used.
            return sorted(matches, key=lambda path: (len(path.parts), str(path)))[0], "sha256_retained_evidence"

    stage_matches = stage_retained_candidates(project_dir, run_tag, genome_id, stage)
    if len(stage_matches) == 1:
        return stage_matches[0], "stage_retained_evidence"

    return None, "unresolved"


def propagate_sequence_metrics_by_sha(candidates: List[Dict[str, object]]) -> None:
    """Fill missing sequence-derived fields from byte-identical resolved candidates."""
    fields = (
        "assembly_bp",
        "n_contigs",
        "n50",
        "largest_contig",
        "gc_percent",
        "n_percent",
    )
    source_by_sha: Dict[str, Dict[str, object]] = {}

    for row in candidates:
        digest = str(row.get("sha256", NA))
        if digest in ("", NA):
            continue
        resolved = str(row.get("resolved_fasta_path", NA))
        has_core = all(row.get(field) not in (None, "", NA) for field in ("assembly_bp", "n_contigs", "n50"))
        if resolved not in ("", NA) and has_core:
            source_by_sha.setdefault(digest, row)

    for row in candidates:
        digest = str(row.get("sha256", NA))
        source = source_by_sha.get(digest)
        if not source:
            continue
        for field in fields:
            if row.get(field) in (None, "", NA) and source.get(field) not in (None, "", NA):
                row[field] = source[field]
        if row.get("resolved_fasta_path") in (None, "", NA):
            row["resolved_fasta_path"] = source.get("resolved_fasta_path", NA)
            row["fasta_resolution_method"] = "sha256_candidate_alias"
            row["status"] = "AVAILABLE"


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
    return project_dir / f"{submission_tsv.stem}_summary"


def first_present(row: Dict[str, str], names: Sequence[str], default: str = NA) -> str:
    for name in names:
        value = row.get(name)
        if value not in (None, "", NA):
            return value
    return default


def parse_duration_seconds(value: object) -> object:
    """Parse common Nextflow duration strings to seconds."""
    if value in (None, "", NA):
        return NA
    text = str(value).strip()
    try:
        return f"{float(text):.6f}"
    except ValueError:
        pass

    total = 0.0
    matched = False
    units = {
        "d": 86400.0,
        "day": 86400.0,
        "days": 86400.0,
        "h": 3600.0,
        "hr": 3600.0,
        "hrs": 3600.0,
        "hour": 3600.0,
        "hours": 3600.0,
        "m": 60.0,
        "min": 60.0,
        "mins": 60.0,
        "minute": 60.0,
        "minutes": 60.0,
        "s": 1.0,
        "sec": 1.0,
        "secs": 1.0,
        "second": 1.0,
        "seconds": 1.0,
        "ms": 0.001,
    }
    for number, unit in re.findall(r"([0-9]*\.?[0-9]+)\s*(ms|days?|d|hours?|hrs?|h|minutes?|mins?|min|m|seconds?|secs?|sec|s)\b", text.lower()):
        total += float(number) * units[unit]
        matched = True
    if matched:
        return f"{total:.6f}"

    # HH:MM:SS[.fraction]
    match = re.fullmatch(r"(\d+):(\d{1,2}):(\d{1,2}(?:\.\d+)?)", text)
    if match:
        return f"{int(match.group(1)) * 3600 + int(match.group(2)) * 60 + float(match.group(3)):.6f}"
    return NA


def parse_memory_bytes(value: object) -> object:
    """Parse common Nextflow memory strings to bytes using binary unit multipliers."""
    if value in (None, "", NA):
        return NA
    text = str(value).strip().replace(",", "")
    match = re.fullmatch(r"([0-9]*\.?[0-9]+)\s*([KMGTPE]?B)?", text, flags=re.IGNORECASE)
    if not match:
        return NA
    number = float(match.group(1))
    unit = (match.group(2) or "B").upper()
    powers = {"B": 0, "KB": 1, "MB": 2, "GB": 3, "TB": 4, "PB": 5, "EB": 6}
    if unit not in powers:
        return NA
    return int(number * (1024 ** powers[unit]))


def parse_percent(value: object) -> object:
    if value in (None, "", NA):
        return NA
    text = str(value).strip().replace("%", "")
    try:
        return f"{float(text):.6f}"
    except ValueError:
        return NA


def parse_trace(trace_path: Path, treatment: str, run_tag: str, job_id: str) -> List[Dict[str, object]]:
    base_missing = {
        "treatment": treatment,
        "run_tag": run_tag,
        "job_id": job_id,
        "process": NA,
        "task_id": NA,
        "native_id": NA,
        "status": "MISSING",
        "submit": NA,
        "duration": NA,
        "realtime": NA,
        "duration_seconds": NA,
        "realtime_seconds": NA,
        "percent_cpu": NA,
        "peak_rss": NA,
        "peak_rss_bytes": NA,
        "peak_rss_gb": NA,
        "peak_vmem": NA,
        "peak_vmem_bytes": NA,
        "rchar": NA,
        "wchar": NA,
        "trace_path": str(trace_path),
    }
    rows = read_tsv(trace_path)
    if not rows:
        return [base_missing]

    out: List[Dict[str, object]] = []
    for row in rows:
        status = safe_text(first_present(row, ["status"], NA)).upper()
        if status not in TRACE_STATUS:
            status = safe_text(first_present(row, ["status"], NA)).upper()
        duration = first_present(row, ["duration", "time"], NA)
        realtime = first_present(row, ["realtime"], duration)
        peak_rss = first_present(row, ["peak_rss", "rss"], NA)
        peak_vmem = first_present(row, ["peak_vmem", "vmem"], NA)
        rss_bytes = parse_memory_bytes(peak_rss)
        vmem_bytes = parse_memory_bytes(peak_vmem)
        out.append({
            "treatment": treatment,
            "run_tag": run_tag,
            "job_id": job_id,
            "process": first_present(row, ["process", "name"], NA),
            "task_id": first_present(row, ["task_id"], NA),
            "native_id": first_present(row, ["native_id", "nativeId"], NA),
            "status": status,
            "submit": first_present(row, ["submit"], NA),
            "duration": duration,
            "realtime": realtime,
            "duration_seconds": parse_duration_seconds(duration),
            "realtime_seconds": parse_duration_seconds(realtime),
            "percent_cpu": parse_percent(first_present(row, ["%cpu", "cpu", "percent_cpu"], NA)),
            "peak_rss": peak_rss,
            "peak_rss_bytes": rss_bytes,
            "peak_rss_gb": f"{float(rss_bytes) / (1024 ** 3):.6f}" if rss_bytes != NA else NA,
            "peak_vmem": peak_vmem,
            "peak_vmem_bytes": vmem_bytes,
            "rchar": first_present(row, ["rchar"], NA),
            "wchar": first_present(row, ["wchar"], NA),
            "trace_path": str(trace_path),
        })
    return out


def run_status(trace_rows: Sequence[Dict[str, object]]) -> str:
    statuses = {str(row.get("status", NA)).upper() for row in trace_rows}
    if "FAILED" in statuses:
        return "FAILED"
    if "ABORTED" in statuses:
        return "ABORTED"
    if statuses == {"MISSING"}:
        return "MISSING"
    if statuses and statuses.issubset({"COMPLETED", "CACHED"}):
        return "COMPLETED"
    return "INCOMPLETE"


def _tsv_preference(path: Path) -> Tuple[int, int, str]:
    """Prefer raw TSVs over MultiQC wrapper TSVs, then shallow/short paths."""
    name = path.name.lower()
    if "_raw" in name or name.endswith("raw.tsv"):
        rank = 0
    elif "_mqc" in name or "multiqc" in name:
        rank = 2
    else:
        rank = 1
    return (rank, len(path.parts), str(path))


def load_stage_metrics(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, Dict[str, str]]:
    root = project_dir / "results" / run_tag / genome_id
    by_stage: Dict[str, Dict[str, str]] = {}
    if not root.exists():
        return by_stage
    paths = [p for p in root.rglob("*.tsv") if "assembly" in p.name.lower() and "stat" in p.name.lower()]
    for path in sorted(paths, key=_tsv_preference):
        for row in read_tsv(path):
            stage = first_present(row, ["stage", "sample", "assembly_name", "candidate"], "")
            if stage:
                # First (preferred) value for a field wins; later files only fill gaps.
                existing = by_stage.setdefault(stage, {"_stage_qc_path": str(path)})
                for key, value in row.items():
                    if value not in (None, "") and existing.get(key) in (None, "", NA):
                        existing[key] = value
    return by_stage


def normalize_stage_hint(text: str) -> str:
    value = text.lower()
    if "hifiasm" in value:
        return "hifiasm_primary"
    match = re.search(r"racon[_-]?(?:round[_-]?)?(\d+)", value)
    if match:
        return f"racon_round_{match.group(1)}"
    if "medaka" in value:
        return "medaka"
    if "purged" in value or "purge" in value:
        return "purged"
    if "flye" in value:
        return "flye"
    if "final" in value:
        return "final_assembly"
    return ""


def mapping_row_has_metrics(row: Dict[str, str]) -> bool:
    return any(first_present(row, [key], "") != "" for key in MAPPING_KEYS)


def load_mapping_metrics(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, Dict[str, str]]:
    """Discover mapping metrics by candidate/stage without cross-assigning them."""
    root = project_dir / "results" / run_tag / genome_id
    by_stage: Dict[str, Dict[str, str]] = {}
    if not root.exists():
        return by_stage

    candidates: List[Path] = []
    for path in root.rglob("*.tsv"):
        name = path.name.lower()
        if "mapping" in name and ("read" in name or "final" in name or "hifiasm" in name or "qc" in name):
            candidates.append(path)
        elif name == "assembly_candidate_comparison.tsv":
            candidates.append(path)

    for path in sorted(set(candidates), key=_tsv_preference):
        for row in read_tsv(path):
            if not mapping_row_has_metrics(row):
                continue
            explicit = first_present(
                row,
                ["stage", "assembly_stage", "candidate_stage", "candidate", "assembly_name", "sample"],
                "",
            )
            stage = normalize_stage_hint(explicit) or normalize_stage_hint(str(path))
            if not stage:
                # A mapping file explicitly labelled final is safe for final_assembly only.
                if "final" in path.name.lower() or "final" in str(path.parent).lower():
                    stage = "final_assembly"
                else:
                    continue
            existing = by_stage.setdefault(stage, {"_mapping_qc_path": str(path)})
            for key, value in row.items():
                if value not in (None, "") and existing.get(key) in (None, "", NA):
                    existing[key] = value
    return by_stage


def choose_mapping_metrics(
    stage: str,
    is_final: str,
    mapping_by_stage: Dict[str, Dict[str, str]],
) -> Dict[str, str]:
    if stage in mapping_by_stage:
        return mapping_by_stage[stage]
    if is_final.lower() == "true" and "final_assembly" in mapping_by_stage:
        return mapping_by_stage["final_assembly"]
    # A final row may retain a biological stage name such as medaka/racon; only
    # use that stage's own metrics, never a generic final mapping for non-final rows.
    return {}


def load_candidate_comparison(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, Dict[str, str]]:
    root = project_dir / "results" / run_tag / genome_id
    by_stage: Dict[str, Dict[str, str]] = {}
    if not root.exists():
        return by_stage
    for path in sorted(root.rglob("assembly_candidate_comparison.tsv"), key=_tsv_preference):
        for row in read_tsv(path):
            hint = first_present(row, ["stage", "candidate_stage", "candidate", "assembly", "assembler"], "")
            stage = normalize_stage_hint(hint) or normalize_stage_hint(str(row))
            if not stage:
                continue
            existing = by_stage.setdefault(stage, {"_candidate_comparison_path": str(path)})
            for key, value in row.items():
                if value not in (None, "") and existing.get(key) in (None, "", NA):
                    existing[key] = value
    return by_stage


def load_artifact_hashes(project_dir: Path, run_tag: str, genome_id: str) -> Tuple[Dict[str, str], Dict[str, str]]:
    root = project_dir / "results" / run_tag / genome_id
    exact: Dict[str, str] = {}
    basename_values: Dict[str, set] = defaultdict(set)
    if not root.exists():
        return exact, {}
    for manifest in root.rglob("*.artifacts.tsv"):
        for row in read_tsv(manifest):
            rel = first_present(row, ["relative_path", "path", "artifact"], "")
            digest = first_present(row, ["SHA256", "sha256"], "")
            if rel and digest:
                norm = str(Path(rel))
                exact[norm] = digest
                basename_values[Path(norm).name].add(digest)
    unique_basename = {name: next(iter(values)) for name, values in basename_values.items() if len(values) == 1}
    return exact, unique_basename


def lookup_artifact_sha(fasta_value: str, exact: Dict[str, str], basename: Dict[str, str]) -> str:
    if not fasta_value or fasta_value == NA:
        return NA
    path = Path(fasta_value)
    variants = [str(path), path.as_posix()]
    for value in variants:
        if value in exact:
            return exact[value]
    return basename.get(path.name, NA)


def load_busco_metrics(project_dir: Path, run_tag: str, genome_id: str) -> Dict[str, Dict[str, object]]:
    """Best-effort BUSCO discovery by stage. Missing BUSCO remains NA; nothing is executed."""
    root = project_dir / "results" / run_tag / genome_id
    by_stage: Dict[str, Dict[str, object]] = {}
    if not root.exists():
        return by_stage
    files = sorted(
        set(
            [p for p in root.rglob("short_summary*.txt") if "busco" in str(p).lower()]
            + [p for p in root.rglob("*.txt") if "busco" in p.name.lower() and "summary" in p.name.lower()]
        ),
        key=lambda p: (len(p.parts), str(p)),
    )
    pattern = re.compile(
        r"C:([0-9.]+)%\[S:([0-9.]+)%,D:([0-9.]+)%\],F:([0-9.]+)%,M:([0-9.]+)%"
    )
    for path in files:
        text = path.read_text(encoding="utf-8", errors="replace")
        match = pattern.search(text)
        if not match:
            continue
        stage = normalize_stage_hint(str(path)) or "final_assembly"
        if stage in by_stage:
            continue
        by_stage[stage] = {
            "busco_complete_percent": match.group(1),
            "busco_single_copy_percent": match.group(2),
            "busco_duplicated_percent": match.group(3),
            "busco_fragmented_percent": match.group(4),
            "busco_missing_percent": match.group(5),
            "busco_source_path": str(path),
        }
    return by_stage


def choose_busco_metrics(stage: str, is_final: str, busco_by_stage: Dict[str, Dict[str, object]]) -> Dict[str, object]:
    if stage in busco_by_stage:
        return busco_by_stage[stage]
    if is_final.lower() == "true" and "final_assembly" in busco_by_stage:
        return busco_by_stage["final_assembly"]
    return {}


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


def summarize_candidates(
    project_dir: Path,
    submission_rows: Sequence[Dict[str, str]],
    genome_id: str,
) -> List[Dict[str, object]]:
    candidates: List[Dict[str, object]] = []
    hash_cache: Dict[str, str] = {}
    retained_cache: Dict[Tuple[str, str], List[Path]] = {}
    stats_cache: Dict[str, Dict[str, object]] = {}

    for submitted in submission_rows:
        treatment = submitted["treatment"]
        run_tag = submitted["run_tag"]
        job_id = submitted["job_id"]
        manifest = project_dir / "manifests" / "runs" / run_tag / "assembly_outputs.tsv"
        stage_metrics = load_stage_metrics(project_dir, run_tag, genome_id)
        mapping_by_stage = load_mapping_metrics(project_dir, run_tag, genome_id)
        comparison_by_stage = load_candidate_comparison(project_dir, run_tag, genome_id)
        artifact_exact, artifact_basename = load_artifact_hashes(project_dir, run_tag, genome_id)
        busco_by_stage = load_busco_metrics(project_dir, run_tag, genome_id)
        rows = read_tsv(manifest)
        if not rows:
            candidates.append(missing_candidate(treatment, run_tag, job_id, genome_id, manifest))
            continue

        for row in rows:
            if genome_id != NA and row.get("genome_id") not in (None, "", genome_id):
                continue

            stage = row.get("stage", NA)
            manifest_fasta_value = row.get("fasta_path", NA)
            digest = first_present(row, ["sha256"], "")
            artifact_sha = lookup_artifact_sha(
                manifest_fasta_value,
                artifact_exact,
                artifact_basename,
            )
            authoritative_sha = digest or (artifact_sha if artifact_sha != NA else "")

            fasta_path, resolution_method = resolve_candidate_fasta(
                project_dir=project_dir,
                run_tag=run_tag,
                genome_id=genome_id,
                manifest_fasta_value=manifest_fasta_value,
                authoritative_sha256=authoritative_sha,
                stage=stage,
                hash_cache=hash_cache,
                retained_cache=retained_cache,
            )

            if not digest and fasta_path and fasta_path.exists():
                digest = cached_sha256(fasta_path, hash_cache)
            digest = digest or NA

            stats = dict(stage_metrics.get(stage, {}))
            if fasta_path and fasta_path.exists():
                stats_key = digest if digest not in ("", NA) else str(fasta_path.resolve())
                direct_stats = stats_cache.get(stats_key)
                if direct_stats is None:
                    direct_stats = fasta_stats(fasta_path)
                    stats_cache[stats_key] = direct_stats
                # Direct sequence content is authoritative for biological bp/contig statistics.
                stats.update({k: str(v) for k, v in direct_stats.items()})

            mapping_metrics = choose_mapping_metrics(stage, row.get("is_final", ""), mapping_by_stage)
            busco = choose_busco_metrics(stage, row.get("is_final", ""), busco_by_stage)
            comparison = comparison_by_stage.get(stage, {})
            merged_mapping = dict(comparison)
            merged_mapping.update(mapping_metrics)

            # Never substitute size_bytes for biological sequence length.
            assembly_bp = first_present(stats, ["total_bp"], NA)
            n_contigs = first_present(stats, ["n_contigs", "contigs"], NA)
            n50 = first_present(stats, ["n50", "N50"], NA)
            largest = first_present(stats, ["largest_contig", "largest_contig_bp"], NA)
            gc_percent = first_present(stats, ["gc_percent", "GC_percent", "gc"], NA)
            n_percent = first_present(stats, ["n_percent", "N_percent"], NA)

            resolved_value = str(fasta_path) if fasta_path else NA
            candidates.append({
                "treatment": treatment,
                "run_tag": run_tag,
                "job_id": job_id,
                "genome_id": row.get("genome_id", genome_id),
                "candidate_label": candidate_label(stage, row.get("is_final", "")),
                "stage": stage,
                "assembler": row.get("assembler", NA),
                "polish_strategy": row.get("polish_strategy", NA),
                "is_final": row.get("is_final", NA),
                # Preserve the historical field for report compatibility and add
                # explicit provenance for stale-path recovery.
                "fasta_path": manifest_fasta_value,
                "manifest_fasta_path": manifest_fasta_value,
                "resolved_fasta_path": resolved_value,
                "fasta_resolution_method": resolution_method,
                "size_bytes": row.get("size_bytes", NA),
                "assembly_bp": assembly_bp,
                "n_contigs": n_contigs,
                "n50": n50,
                "largest_contig": largest,
                "gc_percent": gc_percent,
                "n_percent": n_percent,
                "mapping_rate_percent": first_present(merged_mapping, ["mapping_rate_percent"], NA),
                "aligned_query_bases_percent_of_input": first_present(merged_mapping, ["aligned_query_bases_percent_of_input"], NA),
                "aligned_query_bases_per_assembly_bp": first_present(merged_mapping, ["aligned_query_bases_per_assembly_bp"], NA),
                "mean_mapq_primary": first_present(merged_mapping, ["mean_mapq_primary"], NA),
                "busco_complete_percent": busco.get("busco_complete_percent", NA),
                "busco_single_copy_percent": busco.get("busco_single_copy_percent", NA),
                "busco_duplicated_percent": busco.get("busco_duplicated_percent", NA),
                "busco_fragmented_percent": busco.get("busco_fragmented_percent", NA),
                "busco_missing_percent": busco.get("busco_missing_percent", NA),
                "sha256": digest,
                "artifact_sha256": artifact_sha,
                "duplicate_group": NA,
                "duplicate_count": NA,
                "status": "AVAILABLE" if fasta_path and fasta_path.exists() else "AVAILABLE_FASTA_NOT_FOUND",
                "source_manifest": str(manifest),
                "stage_qc_path": stats.get("_stage_qc_path", NA),
                "mapping_qc_path": merged_mapping.get("_mapping_qc_path", merged_mapping.get("_candidate_comparison_path", NA)),
                "candidate_comparison_path": comparison.get("_candidate_comparison_path", NA),
                "busco_source_path": busco.get("busco_source_path", NA),
            })

    # Byte-identical aliases (e.g. final_assembly == medaka/racon/purged) may
    # legitimately point at stale compatibility paths.  Reuse already verified
    # sequence-derived metrics and a resolved path from the same SHA256.
    propagate_sequence_metrics_by_sha(candidates)
    assign_duplicate_groups(candidates)
    return sorted(
        candidates,
        key=lambda r: (str(r.get("genome_id", "")), stage_sort_key(r), str(r.get("run_tag", ""))),
    )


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
        "manifest_fasta_path": NA,
        "resolved_fasta_path": NA,
        "fasta_resolution_method": "unresolved",
        "size_bytes": NA,
        "assembly_bp": NA,
        "n_contigs": NA,
        "n50": NA,
        "largest_contig": NA,
        "gc_percent": NA,
        "n_percent": NA,
        "mapping_rate_percent": NA,
        "aligned_query_bases_percent_of_input": NA,
        "aligned_query_bases_per_assembly_bp": NA,
        "mean_mapq_primary": NA,
        "busco_complete_percent": NA,
        "busco_single_copy_percent": NA,
        "busco_duplicated_percent": NA,
        "busco_fragmented_percent": NA,
        "busco_missing_percent": NA,
        "sha256": NA,
        "artifact_sha256": NA,
        "duplicate_group": NA,
        "duplicate_count": NA,
        "status": "MISSING_ASSEMBLY_MANIFEST",
        "source_manifest": str(manifest),
        "stage_qc_path": NA,
        "mapping_qc_path": NA,
        "candidate_comparison_path": NA,
        "busco_source_path": NA,
    }


def assign_duplicate_groups(candidates: List[Dict[str, object]]) -> None:
    by_hash: Dict[str, List[Dict[str, object]]] = defaultdict(list)
    for row in candidates:
        digest = str(row.get("sha256", NA))
        if digest not in ("", NA):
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


def summarize_sequence_lengths(project_dir: Path, candidates: Sequence[Dict[str, object]]) -> List[Dict[str, object]]:
    """Emit long-form per-sequence lengths for downstream R distribution/Nx plots.

    Resolved retained-evidence paths are used rather than stale manifest paths.
    FASTA parsing is cached by authoritative SHA256 when available so identical
    aliases do not repeatedly read the same large sequence file.
    """
    out: List[Dict[str, object]] = []
    cache: Dict[str, List[Tuple[str, int]]] = {}

    for candidate in candidates:
        resolved_value = str(candidate.get("resolved_fasta_path", NA))
        if resolved_value in ("", NA):
            continue
        fasta_path = Path(resolved_value)
        if not fasta_path.exists() or not fasta_path.is_file():
            continue

        digest = str(candidate.get("sha256", NA))
        key = f"sha256:{digest}" if digest not in ("", NA) else f"path:{fasta_path.resolve()}"
        if key not in cache:
            cache[key] = fasta_records(fasta_path)
        records = cache[key]

        ranked = sorted(records, key=lambda item: (-item[1], item[0]))
        total = sum(length for _, length in ranked)
        cumulative = 0
        for rank, (seq_id, length) in enumerate(ranked, start=1):
            cumulative += length
            out.append({
                "treatment": candidate.get("treatment", NA),
                "run_tag": candidate.get("run_tag", NA),
                "job_id": candidate.get("job_id", NA),
                "genome_id": candidate.get("genome_id", NA),
                "candidate_label": candidate.get("candidate_label", NA),
                "stage": candidate.get("stage", NA),
                "assembler": candidate.get("assembler", NA),
                "polish_strategy": candidate.get("polish_strategy", NA),
                "is_final": candidate.get("is_final", NA),
                "sha256": candidate.get("sha256", NA),
                "duplicate_group": candidate.get("duplicate_group", NA),
                "sequence_id": seq_id,
                "sequence_rank": rank,
                "length_bp": length,
                "cumulative_bp": cumulative,
                "cumulative_fraction": f"{cumulative / total:.10f}" if total else NA,
            })
    return out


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
    """Return biological Flye assembly bp, never manifest file size in bytes."""
    manifest = project_dir / "manifests" / "runs" / run_tag / "assembly_outputs.tsv"
    hash_cache: Dict[str, str] = {}
    retained_cache: Dict[Tuple[str, str], List[Path]] = {}

    for row in read_tsv(manifest):
        if row.get("genome_id") == genome_id and row.get("stage") == "flye":
            digest = first_present(row, ["sha256"], "")
            fasta_path, _ = resolve_candidate_fasta(
                project_dir=project_dir,
                run_tag=run_tag,
                genome_id=genome_id,
                manifest_fasta_value=row.get("fasta_path", ""),
                authoritative_sha256=digest,
                stage="flye",
                hash_cache=hash_cache,
                retained_cache=retained_cache,
            )
            if fasta_path and fasta_path.exists():
                return fasta_stats(fasta_path).get("total_bp", NA)

    # If retained FASTA resolution is unavailable, an explicit stage-QC total_bp
    # remains valid biological sequence length.
    stage_metrics = load_stage_metrics(project_dir, run_tag, genome_id).get("flye", {})
    return first_present(stage_metrics, ["total_bp"], NA)


def summarize_purge_dups(project_dir: Path, submission_rows: Sequence[Dict[str, str]], genome_id: str) -> List[Dict[str, object]]:
    rows: List[Dict[str, object]] = []
    for submitted in submission_rows:
        treatment = submitted["treatment"]
        run_tag = submitted["run_tag"]
        root = project_dir / "results" / run_tag / genome_id
        purge_dirs: List[Path] = []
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


def to_float(value: object) -> Optional[float]:
    try:
        if value in (None, "", NA):
            return None
        return float(str(value).replace(",", "").replace("%", ""))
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
    return [row for row in candidates if str(row.get("status", "")).startswith("AVAILABLE")]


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
        '<style>text{font-family:Arial,sans-serif;font-size:13px}.title{font-size:18px;font-weight:bold}.bar{fill:#4c78a8}.label{fill:#222}.value{fill:#222}</style>',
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


def write_markdown(
    path: Path,
    submission_rows: Sequence[Dict[str, str]],
    trace_rows: Sequence[Dict[str, object]],
    candidates: Sequence[Dict[str, object]],
    purge_rows: Sequence[Dict[str, object]],
) -> None:
    final_rows = final_candidates(candidates)
    status_by_run: Dict[str, List[Dict[str, object]]] = {}
    for row in trace_rows:
        status_by_run.setdefault(str(row["run_tag"]), []).append(row)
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
    missing = [
        r for r in candidates
        if str(r.get("status", "")).startswith("MISSING")
        or any(r.get(k) == NA for k in ("assembly_bp", "n50"))
    ]
    lines = [
        "# Assembly Test Summary",
        "",
        "This report summarizes discovered outputs only; it does not declare a biologically preferred winner.",
        "",
        "## 1. Run Completion Status",
        markdown_table(["treatment", "run_tag", "job_id", "status"], run_table),
        "",
        "## 2. Assembly Statistics",
        markdown_table(["treatment", "candidate", "stage", "assembly_bp", "n_contigs", "n50", "largest_contig", "gc_percent", "n_percent", "sha256"], [
            [r["treatment"], r["candidate_label"], r["stage"], r["assembly_bp"], r["n_contigs"], r["n50"], r["largest_contig"], r["gc_percent"], r["n_percent"], r["sha256"]]
            for r in candidates if str(r.get("status", "")).startswith("AVAILABLE")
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
        markdown_table(["treatment", "stage", "mapping_rate_percent", "aligned_query_bases_percent_of_input", "aligned_query_bases_per_assembly_bp", "mean_mapq_primary"], [
            [r["treatment"], r["stage"], r["mapping_rate_percent"], r["aligned_query_bases_percent_of_input"], r["aligned_query_bases_per_assembly_bp"], r["mean_mapq_primary"]]
            for r in candidates if any(r.get(key) != NA for key in MAPPING_KEYS)
        ]),
        "",
        "## 6. hifiasm Comparison When Available",
        markdown_table(["treatment", "stage", "assembly_bp", "n_contigs", "n50", "mapping_rate_percent", "sha256"], [
            [r["treatment"], r["stage"], r["assembly_bp"], r["n_contigs"], r["n50"], r["mapping_rate_percent"], r["sha256"]]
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
        ]) if missing else "No missing core assembly metrics were detected.",
        "",
        "## 9. Metric Leaders",
        "\n".join(f"- {item}" for item in metric_leaders),
        "",
        "Per-sequence lengths for downstream distribution/Nx plots are written to `assembly_sequence_lengths.tsv`.",
        "",
    ]
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def main() -> int:
    args = parse_args()
    project_dir = args.project_dir.resolve()
    submission_tsv = args.submission_tsv.resolve()
    output_dir = (args.output_dir or default_output_dir(project_dir, submission_tsv)).resolve()
    submission_rows = read_tsv(submission_tsv)
    validate_submission_rows(submission_rows, submission_tsv)
    report_loaded_submission_rows(submission_rows, submission_tsv)
    require_submission_members(
        submission_rows,
        required_run_tags=args.require_run_tag,
        required_treatments=args.require_treatment,
    )
    genome_id = infer_genome_id(submission_rows, args.genome_id)

    trace_rows: List[Dict[str, object]] = []
    for row in submission_rows:
        trace_rows.extend(parse_trace(
            project_dir / "runs" / row["run_tag"] / "trace.txt",
            row["treatment"],
            row["run_tag"],
            row["job_id"],
        ))

    candidates = summarize_candidates(project_dir, submission_rows, genome_id)
    sequence_lengths = summarize_sequence_lengths(project_dir, candidates)
    purge_rows = summarize_purge_dups(project_dir, submission_rows, genome_id)

    candidate_fields = [
        "treatment", "run_tag", "job_id", "genome_id", "candidate_label", "stage",
        "assembler", "polish_strategy", "is_final", "fasta_path", "manifest_fasta_path",
        "resolved_fasta_path", "fasta_resolution_method", "size_bytes", "assembly_bp", "n_contigs", "n50", "largest_contig", "gc_percent", "n_percent",
        "mapping_rate_percent", "aligned_query_bases_percent_of_input",
        "aligned_query_bases_per_assembly_bp", "mean_mapq_primary",
        "busco_complete_percent", "busco_single_copy_percent", "busco_duplicated_percent",
        "busco_fragmented_percent", "busco_missing_percent",
        "sha256", "artifact_sha256", "duplicate_group", "duplicate_count", "status",
        "source_manifest", "stage_qc_path", "mapping_qc_path", "candidate_comparison_path",
        "busco_source_path",
    ]
    sequence_fields = [
        "treatment", "run_tag", "job_id", "genome_id", "candidate_label", "stage",
        "assembler", "polish_strategy", "is_final", "sha256", "duplicate_group",
        "sequence_id", "sequence_rank", "length_bp", "cumulative_bp", "cumulative_fraction",
    ]
    process_fields = [
        "treatment", "run_tag", "job_id", "process", "task_id", "native_id", "status",
        "submit", "duration", "realtime", "duration_seconds", "realtime_seconds",
        "percent_cpu", "peak_rss", "peak_rss_bytes", "peak_rss_gb", "peak_vmem",
        "peak_vmem_bytes", "rchar", "wchar", "trace_path",
    ]
    purge_fields = [
        "treatment", "run_tag", "job_id", "genome_id", "purge_dir", "purged_fa",
        "hap_fa", "cutoffs", "dups_bed", "raw_flye_bp", "purged_bp", "hap_bp",
        "bp_removed", "percent_removed", "purged_sha256", "hap_sha256", "status",
    ]

    # Freeze the exact submission rows used for this summary so the reporting
    # layer can be audited independently of the caller's shell command.
    write_tsv(output_dir / "submission_rows_used.tsv", SUBMISSION_FIELDS, submission_rows)
    write_tsv(output_dir / "assembly_candidate_summary.tsv", candidate_fields, candidates)
    write_tsv(output_dir / "assembly_sequence_lengths.tsv", sequence_fields, sequence_lengths)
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
    candidate_treatments = sorted({str(row.get("treatment", NA)) for row in candidates})
    print(f"Wrote summary to {output_dir}")
    print(f"Candidate treatments written ({len(candidate_treatments)}): " + ", ".join(candidate_treatments))
    print(f"Submission provenance: {output_dir / 'submission_rows_used.tsv'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

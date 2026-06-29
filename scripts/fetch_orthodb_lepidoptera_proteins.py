#!/usr/bin/env python3
"""
Fetch Lepidoptera OrthoDB protein evidence FASTA for genome annotation.

Default behavior:
  - Uses OrthoDB v12 REST API endpoints, with an optional orthodb_py sanity check.
  - Searches Orthologous Groups (OGs) at the Lepidoptera level (NCBI taxid 7088).
  - Fetches protein FASTA for each OG, filtered to Lepidoptera members.
  - Writes one combined .faa and a metadata TSV suitable for downstream miniprot evidence.

Why REST instead of only orthodb_py methods?
  orthodb_py is a Python interface to the same OrthoDB API, but its public README is minimal.
  The REST endpoints are documented and explicit, so this script remains transparent and easy
  to debug on HPC. If orthodb_py is installed, the script imports it and records the API version.

Recommended first test:
  python fetch_orthodb_lepidoptera_proteins.py \
    --outdir /scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera \
    --max-groups 25 \
    --universal 0.8 \
    --singlecopy 0.8

Fuller pull, still conservative:
  python fetch_orthodb_lepidoptera_proteins.py \
    --outdir /scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera \
    --max-groups 5000 \
    --universal 0.8 \
    --singlecopy 0.8

Notes:
  - OrthoDB /fasta is rate-limited; keep --sleep >= 1.05 seconds.
  - Pulling all Lepidoptera OGs without filters can be very large and slow.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import time
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Tuple

try:
    import requests
except ImportError as exc:
    raise SystemExit(
        "ERROR: Python package 'requests' is required. Install with: conda install requests"
    ) from exc

BASE_URL = "https://data.orthodb.org/v12"
FASTA_HEADER_RE = re.compile(r"^>(\S+)(?:\s+(.*))?$")


def log(msg: str) -> None:
    print(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}", file=sys.stderr, flush=True)


def normalize_fasta_text(text: str) -> str:
    """Normalize line endings and ensure trailing newline."""
    text = text.replace("\r\n", "\n").replace("\r", "\n").strip()
    return text + "\n" if text else ""


def request_with_retries(
    url: str,
    params: Optional[Dict[str, Any]] = None,
    expect_json: bool = True,
    retries: int = 5,
    timeout: int = 90,
) -> Any:
    """GET URL with basic retry handling for 429/5xx/transient errors."""
    last_err: Optional[Exception] = None
    for attempt in range(1, retries + 1):
        try:
            resp = requests.get(url, params=params, timeout=timeout)
            if resp.status_code in {429, 500, 502, 503, 504}:
                wait = min(60, 2**attempt)
                log(
                    f"HTTP {resp.status_code} for {resp.url}; retry {attempt}/{retries} after {wait}s"
                )
                time.sleep(wait)
                continue
            resp.raise_for_status()
            if expect_json:
                return resp.json()
            return resp.text
        except Exception as exc:  # requests exceptions + JSON decode
            last_err = exc
            wait = min(60, 2**attempt)
            log(f"Request failed ({exc}); retry {attempt}/{retries} after {wait}s")
            time.sleep(wait)
    raise RuntimeError(
        f"Request failed after {retries} retries: {url} params={params}: {last_err}"
    )


def unwrap_orthodb_json(payload: Any) -> Any:
    """Return payload['data'] when the standard OrthoDB wrapper is used."""
    if isinstance(payload, dict) and payload.get("status") == "error":
        raise RuntimeError(f"OrthoDB API error: {payload.get('message', payload)}")
    if isinstance(payload, dict) and "data" in payload:
        return payload["data"]
    return payload


def get_orthodb_version() -> str:
    """Try orthodb_py first; fall back to REST."""
    try:
        import orthodb  # type: ignore

        api = orthodb.OdbAPI()
        version = api.version()
        return f"orthodb_py:{version}"
    except Exception as exc:
        log(
            f"orthodb_py import/version check unavailable ({exc}); falling back to REST version"
        )
        text = request_with_retries(
            f"{BASE_URL}/orthodb_release_id", expect_json=False, timeout=30
        )
        return f"rest:{text.strip().strip(chr(34))}"


def search_og_page(
    level: int,
    species: Optional[str],
    query: Optional[str],
    universal: Optional[float],
    singlecopy: Optional[float],
    take: int,
    skip: int,
) -> Tuple[List[str], Optional[int], Any]:
    params: Dict[str, Any] = {"level": level, "take": take, "skip": skip}
    if species:
        params["species"] = species
    if query:
        params["query"] = query
    if universal is not None:
        params["universal"] = universal
    if singlecopy is not None:
        params["singlecopy"] = singlecopy

    payload = request_with_retries(
        f"{BASE_URL}/search", params=params, expect_json=True
    )
    count = payload.get("count") if isinstance(payload, dict) else None
    data = unwrap_orthodb_json(payload)

    ogs: List[str] = []
    if isinstance(data, list):
        # Usually a list of OG IDs; tolerate dict records too.
        for item in data:
            if isinstance(item, str):
                ogs.append(item)
            elif isinstance(item, dict):
                for key in ("id", "og", "og_id", "pub_og_id"):
                    if key in item:
                        ogs.append(str(item[key]))
                        break
    elif isinstance(data, dict):
        # Be defensive against alternate response shapes.
        for key in ("data", "ogs", "ids", "results"):
            if key in data and isinstance(data[key], list):
                for item in data[key]:
                    if isinstance(item, str):
                        ogs.append(item)
                    elif isinstance(item, dict):
                        for subkey in ("id", "og", "og_id", "pub_og_id"):
                            if subkey in item:
                                ogs.append(str(item[subkey]))
                                break
                break

    return ogs, count, payload


def iter_og_ids(
    level: int,
    species: Optional[str],
    query: Optional[str],
    universal: Optional[float],
    singlecopy: Optional[float],
    page_size: int,
    max_groups: int,
) -> Iterable[str]:
    seen = set()
    skip = 0
    total_reported: Optional[int] = None
    while True:
        ogs, count, _payload = search_og_page(
            level=level,
            species=species,
            query=query,
            universal=universal,
            singlecopy=singlecopy,
            take=page_size,
            skip=skip,
        )
        if total_reported is None and count is not None:
            total_reported = int(count)
            log(f"OrthoDB search reports {total_reported} matching OGs")

        if not ogs:
            log("No more OGs returned")
            break

        for og in ogs:
            if og not in seen:
                seen.add(og)
                yield og
                if max_groups > 0 and len(seen) >= max_groups:
                    log(f"Reached --max-groups {max_groups}")
                    return

        skip += len(ogs)
        if total_reported is not None and skip >= total_reported:
            break
        if len(ogs) < page_size:
            break


def fetch_fasta_for_og(
    og_id: str, species_filter: str, seqtype: str = "protein"
) -> str:
    params = {"id": og_id, "species": species_filter, "seqtype": seqtype}
    text = request_with_retries(f"{BASE_URL}/fasta", params=params, expect_json=False)
    return normalize_fasta_text(text)


def parse_fasta_records(
    fasta_text: str, og_id: str
) -> Iterable[Tuple[str, str, str, str]]:
    """Yield (header, gene_id, description, sequence)."""
    header: Optional[str] = None
    seq_parts: List[str] = []

    def emit() -> Optional[Tuple[str, str, str, str]]:
        if header is None:
            return None
        seq = "".join(seq_parts).replace(" ", "").replace("\t", "").upper()
        if not seq:
            return None
        m = FASTA_HEADER_RE.match(header)
        gene_id = m.group(1) if m else header[1:].split()[0]
        desc = m.group(2) if m and m.group(2) else ""
        clean_header = f">{gene_id} orthodb_og={og_id} {desc}".strip()
        return clean_header, gene_id, desc, seq

    for line in fasta_text.splitlines():
        if not line:
            continue
        if line.startswith(">"):
            rec = emit()
            if rec:
                yield rec
            header = line
            seq_parts = []
        else:
            seq_parts.append(line.strip())
    rec = emit()
    if rec:
        yield rec


def write_wrapped_sequence(handle, sequence: str, width: int = 80) -> None:
    for i in range(0, len(sequence), width):
        handle.write(sequence[i : i + width] + "\n")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Fetch OrthoDB Lepidoptera protein FASTA evidence for miniprot/genome annotation."
    )
    parser.add_argument("--outdir", required=True, help="Output directory")
    parser.add_argument(
        "--prefix", default="orthodb_lepidoptera", help="Output filename prefix"
    )
    parser.add_argument(
        "--level",
        type=int,
        default=7088,
        help="OrthoDB/NCBI taxid level; default Lepidoptera=7088",
    )
    parser.add_argument(
        "--species-filter",
        default="7088",
        help="Species/clade filter passed to /fasta for each OG; default 7088 Lepidoptera",
    )
    parser.add_argument(
        "--species-search",
        default=None,
        help="Optional species/clade filter passed to /search. Usually omit when --level is set.",
    )
    parser.add_argument(
        "--query", default=None, help="Optional OrthoDB text query filter"
    )
    parser.add_argument(
        "--universal",
        type=float,
        default=None,
        help="Optional phyloprofile presence filter: 1.0, 0.9, or 0.8 are typical",
    )
    parser.add_argument(
        "--singlecopy",
        type=float,
        default=None,
        help="Optional single-copy filter: 1.0, 0.9, or 0.8 are typical",
    )
    parser.add_argument(
        "--page-size",
        type=int,
        default=1000,
        help="OG IDs per /search request; max documented value is 10000",
    )
    parser.add_argument(
        "--max-groups",
        type=int,
        default=100,
        help="Maximum OGs to fetch. Use 0 for no cap. Default 100 for safe pilot behavior.",
    )
    parser.add_argument(
        "--sleep",
        type=float,
        default=1.10,
        help="Seconds to sleep between /fasta calls; OrthoDB documents 1 request/sec limit",
    )
    parser.add_argument(
        "--dedup-sequences",
        action="store_true",
        help="Deduplicate identical amino-acid sequences across OGs",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="Append-safe mode: skip OG IDs already listed in metadata TSV",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Only search and write OG list; do not fetch FASTA",
    )
    args = parser.parse_args()

    outdir = Path(args.outdir).expanduser().resolve()
    outdir.mkdir(parents=True, exist_ok=True)

    faa_path = outdir / f"{args.prefix}.faa"
    meta_path = outdir / f"{args.prefix}.metadata.tsv"
    og_list_path = outdir / f"{args.prefix}.og_ids.txt"
    run_json_path = outdir / f"{args.prefix}.run.json"

    version = get_orthodb_version()
    log(f"Using OrthoDB API version info: {version}")

    run_info = {
        "orthodb_version": version,
        "base_url": BASE_URL,
        "level": args.level,
        "species_filter": args.species_filter,
        "species_search": args.species_search,
        "query": args.query,
        "universal": args.universal,
        "singlecopy": args.singlecopy,
        "max_groups": args.max_groups,
        "sleep": args.sleep,
        "dedup_sequences": args.dedup_sequences,
        "created_at": time.strftime("%Y-%m-%d %H:%M:%S"),
    }
    run_json_path.write_text(json.dumps(run_info, indent=2) + "\n")

    existing_ogs = set()
    if args.resume and meta_path.exists():
        with meta_path.open() as fh:
            next(fh, None)
            for line in fh:
                fields = line.rstrip("\n").split("\t")
                if fields:
                    existing_ogs.add(fields[0])
        log(f"Resume mode: found {len(existing_ogs)} OGs already in metadata")

    og_ids: List[str] = []
    for og_id in iter_og_ids(
        level=args.level,
        species=args.species_search,
        query=args.query,
        universal=args.universal,
        singlecopy=args.singlecopy,
        page_size=args.page_size,
        max_groups=args.max_groups,
    ):
        og_ids.append(og_id)

    og_list_path.write_text("\n".join(og_ids) + "\n")
    log(f"Wrote OG list: {og_list_path} ({len(og_ids)} OGs)")

    if args.dry_run:
        log("Dry run complete; not fetching FASTA")
        return 0

    if args.resume and faa_path.exists():
        faa_mode = "a"
        meta_mode = "a"
        write_meta_header = False
    else:
        faa_mode = "w"
        meta_mode = "w"
        write_meta_header = True

    seen_seq_hashes = set()
    if args.dedup_sequences and args.resume and meta_path.exists():
        with meta_path.open() as fh:
            header = next(fh, "").rstrip("\n").split("\t")
            if "seq_sha256" in header:
                idx = header.index("seq_sha256")
                for line in fh:
                    fields = line.rstrip("\n").split("\t")
                    if len(fields) > idx:
                        seen_seq_hashes.add(fields[idx])

    total_records = 0
    total_ogs_with_records = 0
    total_ogs_empty = 0

    with faa_path.open(faa_mode) as faa, meta_path.open(meta_mode) as meta:
        if write_meta_header:
            meta.write(
                "og_id\tgene_id\tdescription\taa_len\tseq_sha256\tspecies_filter\tlevel\n"
            )

        for idx, og_id in enumerate(og_ids, start=1):
            if og_id in existing_ogs:
                log(f"[{idx}/{len(og_ids)}] skipping already fetched OG {og_id}")
                continue

            log(f"[{idx}/{len(og_ids)}] fetching FASTA for OG {og_id}")
            fasta_text = fetch_fasta_for_og(og_id, species_filter=args.species_filter)
            records = list(parse_fasta_records(fasta_text, og_id=og_id))
            if not records:
                total_ogs_empty += 1
                log(f"  no FASTA records returned for {og_id}")
            else:
                total_ogs_with_records += 1

            kept = 0
            for header, gene_id, desc, seq in records:
                seq_hash = hashlib.sha256(seq.encode()).hexdigest()
                if args.dedup_sequences and seq_hash in seen_seq_hashes:
                    continue
                seen_seq_hashes.add(seq_hash)
                faa.write(header + "\n")
                write_wrapped_sequence(faa, seq)
                meta.write(
                    f"{og_id}\t{gene_id}\t{desc.replace(chr(9), ' ')}\t{len(seq)}\t{seq_hash}\t{args.species_filter}\t{args.level}\n"
                )
                total_records += 1
                kept += 1
            faa.flush()
            meta.flush()
            log(f"  kept {kept}/{len(records)} records")
            time.sleep(max(0, args.sleep))

    log(f"Done. FASTA: {faa_path}")
    log(f"Metadata: {meta_path}")
    log(
        f"OGs with records: {total_ogs_with_records}; empty: {total_ogs_empty}; records kept: {total_records}"
    )
    if total_records == 0:
        log(
            "WARNING: no records were written. Inspect OG list and try a smaller/different filter."
        )
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

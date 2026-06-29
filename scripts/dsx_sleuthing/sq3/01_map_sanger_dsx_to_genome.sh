#!/bin/bash
set -euo pipefail

# ============================================================
# 01_map_sanger_dsx_to_genome.sh
#
# Purpose:
#   Map experimentally derived Z. cesonia dsxA and dsxB
#   nucleotide/cDNA sequences to the focal genome assembly.
#
# Evidence produced:
#   - splice-aware minimap2 PAF alignments
#   - CIGAR and cs tags for exon/intron inspection
#   - primary-hit coordinate summary
#   - BED files for dsxA and dsxB
#   - combined tandem-locus BED
#   - combined locus FASTA with configurable flanks
#   - input checksums, tool versions, and run metadata
#
# Coordinate conventions:
#   - PAF and BED: 0-based, half-open
#   - human-readable summary: 1-based, inclusive
#   - samtools faidx region: 1-based, inclusive
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

DSX_A="/scratch/vzf0010/dsx_fasta_files/zc_dsxA.fa"
DSX_B="/scratch/vzf0010/dsx_fasta_files/zc_dsxB.fa"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/01_sanger_to_genome"

THREADS=8
FLANK=20000

# Use the verified functional-annotation Python environment directly.
PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/01_map_sanger_dsx_to_genome.log"

mkdir -p "$OUTDIR"

# Preserve prior runs and expose the newest run through "latest".
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "01 — Map Z. cesonia Sanger dsx sequences to genome"
echo "============================================================"
echo "Run ID:      $RUN_ID"
echo "Date:        $(date --iso-8601=seconds)"
echo "Host:        $(hostname)"
echo "Genome:      $ZC_GENOME"
echo "dsxA query:  $DSX_A"
echo "dsxB query:  $DSX_B"
echo "Output:      $OUTDIR"
echo "Threads:     $THREADS"
echo "Flank:       $FLANK bp"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

for path in "$ZC_GENOME" "$DSX_A" "$DSX_B" "$PYTHON"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

# Confirm queries are nucleotide FASTA files.
for query in "$DSX_A" "$DSX_B"; do
    invalid_count=$(
        awk '
            /^>/ {next}
            {
                sequence=toupper($0)
                gsub(/[[:space:]]/, "", sequence)
                gsub(/[ACGTNRYKMSWBDHVU.-]/, "", sequence)
                invalid += length(sequence)
            }
            END {print invalid+0}
        ' "$query"
    )

    if (( invalid_count > 0 )); then
        echo "ERROR: non-nucleotide characters detected in $query" >&2
        exit 1
    fi
done

# ----------------------------
# INPUT PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"
    for item in \
        "genome	$ZC_GENOME" \
        "dsxA	$DSX_A" \
        "dsxB	$DSX_B"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

# ----------------------------
# LOAD AND VERIFY MINIMAP2
# ----------------------------

module purge
module load minimap2

MINIMAP2="$(command -v minimap2)"

if [[ -z "$MINIMAP2" || ! -x "$MINIMAP2" ]]; then
    echo "ERROR: minimap2 was not found after module loading." >&2
    exit 1
fi

{
    echo -e "tool\texecutable\tversion"
    printf 'minimap2\t%s\t' "$MINIMAP2"
    minimap2 --version
} > "$OUTDIR/tool_versions.tsv"

echo "minimap2: $MINIMAP2"
minimap2 --version
echo

# ----------------------------
# MAP SANGER cDNA SEQUENCES
# ----------------------------

map_query() {
    local label="$1"
    local query="$2"

    local paf="$OUTDIR/${label}_vs_genome.paf"
    local stderr_log="$OUTDIR/${label}_minimap2.stderr.log"

    echo "Mapping $label..."

    "$MINIMAP2" \
        -x splice \
        -c \
        --cs=long \
        -t "$THREADS" \
        "$ZC_GENOME" \
        "$query" \
        > "$paf" \
        2> "$stderr_log"

    if [[ ! -s "$paf" ]]; then
        echo "ERROR: minimap2 produced no alignments for $label" >&2
        exit 1
    fi

    echo "  PAF: $paf"
}

map_query "dsxA" "$DSX_A"
map_query "dsxB" "$DSX_B"

# ----------------------------
# PARSE PRIMARY ALIGNMENTS
# ----------------------------

"$PYTHON" - \
    "$OUTDIR/dsxA_vs_genome.paf" \
    "$OUTDIR/dsxB_vs_genome.paf" \
    "$OUTDIR" \
    "$FLANK" <<'PY'
from __future__ import annotations

import csv
import sys
from pathlib import Path


dsxa_paf = Path(sys.argv[1])
dsxb_paf = Path(sys.argv[2])
outdir = Path(sys.argv[3])
flank = int(sys.argv[4])


def read_paf(path: Path, label: str) -> list[dict[str, object]]:
    records: list[dict[str, object]] = []

    with path.open() as handle:
        for line_number, line in enumerate(handle, start=1):
            if not line.strip():
                continue

            fields = line.rstrip("\n").split("\t")
            if len(fields) < 12:
                raise ValueError(
                    f"{path}:{line_number}: expected at least 12 PAF fields"
                )

            tags: dict[str, str] = {}
            for tag in fields[12:]:
                pieces = tag.split(":", 2)
                if len(pieces) == 3:
                    tags[pieces[0]] = pieces[2]

            query_length = int(fields[1])
            query_start = int(fields[2])
            query_end = int(fields[3])
            target_length = int(fields[6])
            target_start0 = int(fields[7])
            target_end0 = int(fields[8])
            matches = int(fields[9])
            aligned_block_length = int(fields[10])
            mapq = int(fields[11])

            record = {
                "label": label,
                "query_id": fields[0],
                "query_length": query_length,
                "query_start0": query_start,
                "query_end0": query_end,
                "query_coverage_pct": (
                    100.0 * (query_end - query_start) / query_length
                    if query_length
                    else 0.0
                ),
                "strand": fields[4],
                "target_id": fields[5],
                "target_length": target_length,
                "target_start0": target_start0,
                "target_end0": target_end0,
                "target_start1": target_start0 + 1,
                "target_end1": target_end0,
                "target_span_bp": target_end0 - target_start0,
                "matching_bases": matches,
                "aligned_block_length": aligned_block_length,
                "identity_pct": (
                    100.0 * matches / aligned_block_length
                    if aligned_block_length
                    else 0.0
                ),
                "mapq": mapq,
                "alignment_type": tags.get("tp", ""),
                "cigar": tags.get("cg", ""),
                "cs": tags.get("cs", ""),
                "raw_line": line.rstrip("\n"),
            }
            records.append(record)

    if not records:
        raise ValueError(f"No alignments found in {path}")

    return records


def choose_primary(records: list[dict[str, object]]) -> dict[str, object]:
    primary = [
        record
        for record in records
        if record.get("alignment_type") == "P"
    ]

    candidates = primary if primary else records

    # Prefer mapping quality, then matching bases, then aligned query span.
    return max(
        candidates,
        key=lambda record: (
            int(record["mapq"]),
            int(record["matching_bases"]),
            int(record["query_end0"]) - int(record["query_start0"]),
        ),
    )


all_records: list[dict[str, object]] = []
primary_records: list[dict[str, object]] = []

for path, label in ((dsxa_paf, "dsxA"), (dsxb_paf, "dsxB")):
    records = read_paf(path, label)
    all_records.extend(records)
    primary_records.append(choose_primary(records))

summary_columns = [
    "label",
    "query_id",
    "query_length",
    "query_start0",
    "query_end0",
    "query_coverage_pct",
    "strand",
    "target_id",
    "target_length",
    "target_start0",
    "target_end0",
    "target_start1",
    "target_end1",
    "target_span_bp",
    "matching_bases",
    "aligned_block_length",
    "identity_pct",
    "mapq",
    "alignment_type",
    "cigar",
    "cs",
]

with (outdir / "all_alignments_summary.tsv").open("w", newline="") as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=summary_columns,
        delimiter="\t",
        extrasaction="ignore",
    )
    writer.writeheader()
    writer.writerows(all_records)

with (outdir / "primary_alignment_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=summary_columns,
        delimiter="\t",
        extrasaction="ignore",
    )
    writer.writeheader()
    writer.writerows(primary_records)

# Individual BED files: 0-based, half-open.
for record in primary_records:
    label = str(record["label"])
    with (outdir / f"{label}.primary.bed").open("w") as handle:
        handle.write(
            "\t".join(
                [
                    str(record["target_id"]),
                    str(record["target_start0"]),
                    str(record["target_end0"]),
                    label,
                    str(record["mapq"]),
                    str(record["strand"]),
                ]
            )
            + "\n"
        )

target_ids = {str(record["target_id"]) for record in primary_records}
if len(target_ids) != 1:
    raise RuntimeError(
        "Primary dsxA and dsxB mappings are on different targets: "
        + ", ".join(sorted(target_ids))
    )

target_id = next(iter(target_ids))
target_length = int(primary_records[0]["target_length"])

combined_start0 = min(
    int(record["target_start0"]) for record in primary_records
)
combined_end0 = max(
    int(record["target_end0"]) for record in primary_records
)

flanked_start0 = max(0, combined_start0 - flank)
flanked_end0 = min(target_length, combined_end0 + flank)

with (outdir / "dsxA_dsxB_combined.primary.bed").open("w") as handle:
    handle.write(
        f"{target_id}\t{combined_start0}\t{combined_end0}"
        "\tdsxA_dsxB_tandem_region\t.\t-\n"
    )

with (outdir / "dsxA_dsxB_combined_plus_flank.bed").open("w") as handle:
    handle.write(
        f"{target_id}\t{flanked_start0}\t{flanked_end0}"
        f"\tdsxA_dsxB_tandem_region_plus_{flank}bp\t.\t-\n"
    )

# Human-readable and samtools-compatible coordinates.
with (outdir / "combined_region_coordinates.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "target_id",
            "unflanked_start1",
            "unflanked_end1",
            "flanked_start1",
            "flanked_end1",
            "flank_bp",
        ]
    )
    writer.writerow(
        [
            target_id,
            combined_start0 + 1,
            combined_end0,
            flanked_start0 + 1,
            flanked_end0,
            flank,
        ]
    )

# Tandem spacing using nonoverlapping intervals.
ordered = sorted(
    primary_records,
    key=lambda record: int(record["target_start0"]),
)

left, right = ordered
spacing = int(right["target_start0"]) - int(left["target_end0"])

with (outdir / "tandem_arrangement_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "left_locus",
            "right_locus",
            "target_id",
            "left_end1",
            "right_start1",
            "interlocus_gap_bp",
            "same_strand",
        ]
    )
    writer.writerow(
        [
            left["label"],
            right["label"],
            target_id,
            left["target_end1"],
            right["target_start1"],
            spacing,
            left["strand"] == right["strand"],
        ]
    )
PY

# ----------------------------
# EXTRACT COMBINED LOCUS FASTA
# ----------------------------

module purge
module load gcc/4.8.5
module load samtools/1.20

SAMTOOLS="$(command -v samtools)"

if [[ -z "$SAMTOOLS" || ! -x "$SAMTOOLS" ]]; then
    echo "ERROR: samtools was not found after module loading." >&2
    exit 1
fi

printf 'samtools\t%s\t' "$SAMTOOLS" >> "$OUTDIR/tool_versions.tsv"
samtools --version | head -n 1 >> "$OUTDIR/tool_versions.tsv"

if [[ ! -s "${ZC_GENOME}.fai" ]]; then
    echo "Building FASTA index..."
    samtools faidx "$ZC_GENOME"
fi

read -r TARGET FLANK_START1 FLANK_END1 < <(
    awk -F'\t' '
        NR==2 {
            print $1, $4, $5
        }
    ' "$OUTDIR/combined_region_coordinates.tsv"
)

LOCUS_FASTA="$OUTDIR/zces_dsxA_dsxB_tandem_locus_plus${FLANK}bp.fasta"

samtools faidx \
    "$ZC_GENOME" \
    "${TARGET}:${FLANK_START1}-${FLANK_END1}" \
    > "$LOCUS_FASTA"

if [[ ! -s "$LOCUS_FASTA" ]]; then
    echo "ERROR: combined locus FASTA is empty." >&2
    exit 1
fi

# ----------------------------
# FINAL QC AND SUMMARY
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "genome=$ZC_GENOME"
    echo "dsxA_query=$DSX_A"
    echo "dsxB_query=$DSX_B"
    echo "minimap2_preset=splice"
    echo "threads=$THREADS"
    echo "flank_bp=$FLANK"
    echo "combined_locus_fasta=$LOCUS_FASTA"
} > "$OUTDIR/run_parameters.txt"

echo
echo "============================================================"
echo "Primary alignment summary"
echo "============================================================"
column -t "$OUTDIR/primary_alignment_summary.tsv"

echo
echo "============================================================"
echo "Tandem arrangement"
echo "============================================================"
column -t "$OUTDIR/tandem_arrangement_summary.tsv"

echo
echo "============================================================"
echo "Combined locus coordinates"
echo "============================================================"
column -t "$OUTDIR/combined_region_coordinates.tsv"

echo
echo "Combined locus FASTA:"
ls -lh "$LOCUS_FASTA"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

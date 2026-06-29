#!/bin/bash
set -euo pipefail

# ============================================================
# 04_extract_dsx_locus_rna_evidence.sh
#
# Purpose:
#   Extract and summarize short-read RNA-seq and Iso-Seq evidence
#   across the expanded Z. cesonia dsx structural-curation interval.
#
# Inputs:
#   - frozen script 03 evidence summary
#   - stable STAR coordinate-sorted BAM
#   - stable Iso-Seq minimap2 BAM
#
# Outputs:
#   - locus-only BAMs and indexes
#   - per-base depth files
#   - read-level alignment summaries
#   - splice-junction tables
#   - merged junction-support table
#   - Iso-Seq exon-chain summary
#   - locus-specific coverage summary
#   - audit files, checksums, versions, parameters
#
# This script does NOT:
#   - assign final dsxA/dsxB exon structures
#   - assume STAR library strandedness
#   - modify either source BAM
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ3_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/03_mapping_evidence_summary/latest"

RNA_BAM="/mmfs1/scratch/vzf0010/gen_annot/results/zc_ont_v1/20_annotation/12_star_align/zc_2016_11/star/zc_2016_11.Aligned.sortedByCoord.out.bam"

ISOSEQ_BAM="/mmfs1/scratch/vzf0010/gen_annot/results/zc_ont_v1/20_annotation/01_isoseq_map/1_MFW/map/1_MFW.isoforms.mm2.bam"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/04_rna_evidence"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

THREADS=8

# Minimum MAPQ retained in the read/junction summaries.
MIN_MAPQ=1

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/04_extract_dsx_locus_rna_evidence.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "04 — Extract dsx-locus RNA evidence"
echo "============================================================"
echo "Run ID:       $RUN_ID"
echo "Date:         $(date --iso-8601=seconds)"
echo "Host:         $(hostname)"
echo "Script 03:    $SQ3_RUN"
echo "STAR BAM:     $RNA_BAM"
echo "Iso-Seq BAM:  $ISOSEQ_BAM"
echo "Output:       $OUTDIR"
echo "Threads:      $THREADS"
echo "Minimum MAPQ: $MIN_MAPQ"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ3_RUN/STATUS.txt"
    "$SQ3_RUN/dsx_evidence_intervals.tsv"
    "$SQ3_RUN/dsx_mapping_evidence_audit.tsv"
    "$SQ3_RUN/expanded_structural_curation_interval.bed"
    "$RNA_BAM"
    "${RNA_BAM}.bai"
    "$ISOSEQ_BAM"
    "${ISOSEQ_BAM}.bai"
    "$PYTHON"
)

for path in "${required_files[@]}"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

if ! grep -q '^STATUS=FROZEN$' "$SQ3_RUN/STATUS.txt"; then
    echo "ERROR: script 03 latest run is not marked FROZEN." >&2
    exit 1
fi

if ! grep -q '^RESULT=PASS$' "$SQ3_RUN/STATUS.txt"; then
    echo "ERROR: script 03 latest run is not marked PASS." >&2
    exit 1
fi

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python executable is unavailable: $PYTHON" >&2
    exit 1
fi

# ----------------------------
# LOAD SAMTOOLS
# ----------------------------

module purge
module load gcc/4.8.5
module load samtools/1.20

SAMTOOLS="$(command -v samtools)"

if [[ -z "$SAMTOOLS" || ! -x "$SAMTOOLS" ]]; then
    echo "ERROR: samtools was not found after module loading." >&2
    exit 1
fi

# ----------------------------
# RECOVER FROZEN COORDINATES
# ----------------------------

read -r CONTIG REGION_START1 REGION_END1 < <(
    awk -F'\t' '
        NR > 1 &&
        $1 == "expanded_structural_curation_interval" {
            print $2, $3, $4
        }
    ' "$SQ3_RUN/dsx_evidence_intervals.tsv"
)

if [[ -z "${CONTIG:-}" ]]; then
    echo "ERROR: failed to recover expanded curation interval." >&2
    exit 1
fi

REGION="${CONTIG}:${REGION_START1}-${REGION_END1}"

echo
echo "Expanded curation region: $REGION"

# ----------------------------
# BAM INTEGRITY
# ----------------------------

for bam in "$RNA_BAM" "$ISOSEQ_BAM"; do
    echo "Checking BAM: $bam"
    samtools quickcheck -v "$bam"

    if ! samtools view -H "$bam" \
        | awk -v target="$CONTIG" '
            $1 == "@SQ" {
                for (i = 1; i <= NF; i++) {
                    if ($i == "SN:" target) {
                        found = 1
                    }
                }
            }
            END {
                exit(found ? 0 : 1)
            }
        '
    then
        echo "ERROR: $CONTIG is absent from BAM header: $bam" >&2
        exit 1
    fi
done

# ----------------------------
# INPUT PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "script03_intervals	$SQ3_RUN/dsx_evidence_intervals.tsv" \
        "script03_audit	$SQ3_RUN/dsx_mapping_evidence_audit.tsv" \
        "star_bam	$RNA_BAM" \
        "star_bai	${RNA_BAM}.bai" \
        "isoseq_bam	$ISOSEQ_BAM" \
        "isoseq_bai	${ISOSEQ_BAM}.bai"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

cp "$SQ3_RUN/STATUS.txt" "$OUTDIR/03_STATUS.txt"
cp "$SQ3_RUN/dsx_evidence_intervals.tsv" \
   "$OUTDIR/frozen_dsx_evidence_intervals.tsv"

# ----------------------------
# EXTRACT LOCUS-ONLY BAMS
# ----------------------------

STAR_LOCUS_BAM="$OUTDIR/star_dsx_curation_interval.bam"
ISOSEQ_LOCUS_BAM="$OUTDIR/isoseq_dsx_curation_interval.bam"

echo
echo "Extracting STAR locus BAM..."

samtools view \
    -@ "$THREADS" \
    -b \
    -h \
    "$RNA_BAM" \
    "$REGION" \
    > "$STAR_LOCUS_BAM"

samtools index \
    -@ "$THREADS" \
    "$STAR_LOCUS_BAM"

echo "Extracting Iso-Seq locus BAM..."

samtools view \
    -@ "$THREADS" \
    -b \
    -h \
    "$ISOSEQ_BAM" \
    "$REGION" \
    > "$ISOSEQ_LOCUS_BAM"

samtools index \
    -@ "$THREADS" \
    "$ISOSEQ_LOCUS_BAM"

for bam in "$STAR_LOCUS_BAM" "$ISOSEQ_LOCUS_BAM"; do
    samtools quickcheck -v "$bam"

    if [[ ! -s "$bam" || ! -s "${bam}.bai" ]]; then
        echo "ERROR: locus BAM or index is missing: $bam" >&2
        exit 1
    fi
done

# ----------------------------
# BASIC ALIGNMENT COUNTS
# ----------------------------

{
    echo -e "evidence_source\ttotal_records\tprimary_mapped\tmapq_ge_${MIN_MAPQ}\tsplit_alignments"

    for item in \
        "STAR	$STAR_LOCUS_BAM" \
        "ISOSEQ	$ISOSEQ_LOCUS_BAM"
    do
        label="${item%%$'\t'*}"
        bam="${item#*$'\t'}"

        samtools view "$bam" \
        | awk -v label="$label" -v min_mapq="$MIN_MAPQ" '
            {
                total++

                flag = $2
                mapq = $5
                cigar = $6

                if (!and(flag,4) && !and(flag,256) && !and(flag,2048)) {
                    primary++

                    if (mapq >= min_mapq) {
                        mapq_pass++
                    }

                    if (cigar ~ /N/) {
                        split_reads++
                    }
                }
            }

            END {
                print label "\t" total+0 "\t" primary+0 "\t" \
                      mapq_pass+0 "\t" split_reads+0
            }
        '
    done
} > "$OUTDIR/alignment_count_summary.tsv"

# ----------------------------
# PER-BASE DEPTH
# ----------------------------

STAR_DEPTH="$OUTDIR/star_dsx_curation_interval.depth.tsv"
ISOSEQ_DEPTH="$OUTDIR/isoseq_dsx_curation_interval.depth.tsv"

samtools depth \
    -aa \
    -r "$REGION" \
    "$STAR_LOCUS_BAM" \
    > "$STAR_DEPTH"

samtools depth \
    -aa \
    -r "$REGION" \
    "$ISOSEQ_LOCUS_BAM" \
    > "$ISOSEQ_DEPTH"

# ----------------------------
# PARSE READS, JUNCTIONS, CHAINS
# ----------------------------

"$PYTHON" - \
    "$SAMTOOLS" \
    "$STAR_LOCUS_BAM" \
    "$ISOSEQ_LOCUS_BAM" \
    "$SQ3_RUN/dsx_evidence_intervals.tsv" \
    "$STAR_DEPTH" \
    "$ISOSEQ_DEPTH" \
    "$OUTDIR" \
    "$MIN_MAPQ" <<'PY'
from __future__ import annotations

import csv
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path


samtools = sys.argv[1]
star_bam = Path(sys.argv[2])
isoseq_bam = Path(sys.argv[3])
intervals_path = Path(sys.argv[4])
star_depth_path = Path(sys.argv[5])
isoseq_depth_path = Path(sys.argv[6])
outdir = Path(sys.argv[7])
min_mapq = int(sys.argv[8])

CIGAR_RE = re.compile(r"(\d+)([MIDNSHP=X])")


def read_intervals(path: Path) -> dict[str, dict[str, object]]:
    intervals: dict[str, dict[str, object]] = {}

    with path.open() as handle:
        reader = csv.DictReader(handle, delimiter="\t")
        for row in reader:
            intervals[row["interval_name"]] = {
                "contig": row["contig"],
                "start1": int(row["start1"]),
                "end1": int(row["end1"]),
                "strand": row["strand"],
                "evidence_type": row["evidence_type"],
            }

    return intervals


intervals = read_intervals(intervals_path)

required_intervals = {
    "dsxB_sanger_primary",
    "dsxA_sanger_primary",
    "comparative_protein_union",
    "expanded_structural_curation_interval",
}

missing = required_intervals.difference(intervals)

if missing:
    raise RuntimeError(
        "Missing required evidence intervals: " + ", ".join(sorted(missing))
    )

dsxb = intervals["dsxB_sanger_primary"]
dsxa_sanger = intervals["dsxA_sanger_primary"]
protein_union = intervals["comparative_protein_union"]
curation = intervals["expanded_structural_curation_interval"]

dsxa_start1 = min(
    int(dsxa_sanger["start1"]),
    int(protein_union["start1"]),
)
dsxa_end1 = max(
    int(dsxa_sanger["end1"]),
    int(protein_union["end1"]),
)


def overlaps(
    start1: int,
    end1: int,
    interval_start1: int,
    interval_end1: int,
) -> bool:
    return start1 <= interval_end1 and end1 >= interval_start1


def overlap_bp(
    start1: int,
    end1: int,
    interval_start1: int,
    interval_end1: int,
) -> int:
    return max(
        0,
        min(end1, interval_end1) - max(start1, interval_start1) + 1,
    )


def classify_interval(contig: str, start1: int, end1: int) -> str:
    if contig != curation["contig"]:
        return "off_target"

    hit_b = overlaps(
        start1,
        end1,
        int(dsxb["start1"]),
        int(dsxb["end1"]),
    )
    hit_a = overlaps(
        start1,
        end1,
        dsxa_start1,
        dsxa_end1,
    )

    if hit_a and hit_b:
        return "spans_dsxB_and_dsxA"
    if hit_b:
        return "dsxB"
    if hit_a:
        return "dsxA"
    return "intergenic_or_flank"


def parse_tags(fields: list[str]) -> dict[str, tuple[str, str]]:
    tags: dict[str, tuple[str, str]] = {}

    for field in fields[11:]:
        parts = field.split(":", 2)
        if len(parts) == 3:
            tags[parts[0]] = (parts[1], parts[2])

    return tags


def parse_alignment(
    fields: list[str],
    source: str,
) -> tuple[dict[str, object], list[dict[str, object]], list[tuple[int, int]]]:
    qname = fields[0]
    flag = int(fields[1])
    contig = fields[2]
    start1 = int(fields[3])
    mapq = int(fields[4])
    cigar = fields[5]

    tags = parse_tags(fields)

    ref_pos1 = start1
    aligned_start1 = start1
    aligned_end1 = start1 - 1

    junctions: list[dict[str, object]] = []
    blocks: list[tuple[int, int]] = []

    block_start1 = ref_pos1
    block_end1 = ref_pos1 - 1

    for length_text, operation in CIGAR_RE.findall(cigar):
        length = int(length_text)

        if operation in {"M", "=", "X", "D"}:
            block_end1 = ref_pos1 + length - 1
            ref_pos1 += length
            aligned_end1 = max(aligned_end1, block_end1)

        elif operation == "N":
            if block_end1 >= block_start1:
                blocks.append((block_start1, block_end1))

            intron_start1 = ref_pos1
            intron_end1 = ref_pos1 + length - 1

            junctions.append(
                {
                    "evidence_source": source,
                    "read_id": qname,
                    "contig": contig,
                    "intron_start1": intron_start1,
                    "intron_end1": intron_end1,
                    "intron_length_bp": length,
                    "flag_reverse": bool(flag & 16),
                    "alignment_strand": "-" if flag & 16 else "+",
                    "xs_tag": tags.get("XS", ("", ""))[1],
                    "mapq": mapq,
                    "cigar": cigar,
                }
            )

            ref_pos1 += length
            aligned_end1 = max(aligned_end1, intron_end1)
            block_start1 = ref_pos1
            block_end1 = ref_pos1 - 1

        elif operation in {"I", "S", "H", "P"}:
            # Does not consume reference.
            continue

    if block_end1 >= block_start1:
        blocks.append((block_start1, block_end1))

    read_row = {
        "evidence_source": source,
        "read_id": qname,
        "flag": flag,
        "primary": not bool(flag & (4 | 256 | 2048)),
        "paired": bool(flag & 1),
        "read1": bool(flag & 64),
        "read2": bool(flag & 128),
        "alignment_strand": "-" if flag & 16 else "+",
        "contig": contig,
        "start1": aligned_start1,
        "end1": aligned_end1,
        "span_bp": (
            aligned_end1 - aligned_start1 + 1
            if aligned_end1 >= aligned_start1
            else 0
        ),
        "mapq": mapq,
        "cigar": cigar,
        "junction_count": len(junctions),
        "xs_tag": tags.get("XS", ("", ""))[1],
        "nh_tag": tags.get("NH", ("", ""))[1],
        "classification": classify_interval(
            contig,
            aligned_start1,
            aligned_end1,
        ),
        "dsxB_overlap_bp": overlap_bp(
            aligned_start1,
            aligned_end1,
            int(dsxb["start1"]),
            int(dsxb["end1"]),
        ),
        "dsxA_overlap_bp": overlap_bp(
            aligned_start1,
            aligned_end1,
            dsxa_start1,
            dsxa_end1,
        ),
    }

    return read_row, junctions, blocks


def process_bam(
    bam: Path,
    source: str,
) -> tuple[
    list[dict[str, object]],
    list[dict[str, object]],
    list[dict[str, object]],
]:
    command = [samtools, "view", str(bam)]

    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )

    assert process.stdout is not None

    read_rows: list[dict[str, object]] = []
    junction_rows: list[dict[str, object]] = []
    exon_chain_rows: list[dict[str, object]] = []

    for line in process.stdout:
        fields = line.rstrip("\n").split("\t")

        if len(fields) < 11:
            continue

        read_row, junctions, blocks = parse_alignment(fields, source)

        if not read_row["primary"]:
            continue

        if int(read_row["mapq"]) < min_mapq:
            continue

        read_rows.append(read_row)
        junction_rows.extend(junctions)

        exon_chain_rows.append(
            {
                "evidence_source": source,
                "read_id": read_row["read_id"],
                "contig": read_row["contig"],
                "alignment_strand": read_row["alignment_strand"],
                "xs_tag": read_row["xs_tag"],
                "start1": read_row["start1"],
                "end1": read_row["end1"],
                "mapq": read_row["mapq"],
                "cigar": read_row["cigar"],
                "junction_count": read_row["junction_count"],
                "block_count": len(blocks),
                "exon_chain": ",".join(
                    f"{start}-{end}"
                    for start, end in blocks
                ),
                "classification": read_row["classification"],
            }
        )

    stderr = process.communicate()[1]

    if process.returncode != 0:
        raise RuntimeError(
            f"samtools view failed for {bam}:\n{stderr}"
        )

    return read_rows, junction_rows, exon_chain_rows


star_reads, star_junctions, star_chains = process_bam(
    star_bam,
    "STAR",
)

isoseq_reads, isoseq_junctions, isoseq_chains = process_bam(
    isoseq_bam,
    "ISOSEQ",
)

all_reads = star_reads + isoseq_reads
all_junctions = star_junctions + isoseq_junctions


# ------------------------------------------------------------
# Read-level output
# ------------------------------------------------------------

read_columns = [
    "evidence_source",
    "read_id",
    "flag",
    "primary",
    "paired",
    "read1",
    "read2",
    "alignment_strand",
    "contig",
    "start1",
    "end1",
    "span_bp",
    "mapq",
    "cigar",
    "junction_count",
    "xs_tag",
    "nh_tag",
    "classification",
    "dsxB_overlap_bp",
    "dsxA_overlap_bp",
]

with (outdir / "rna_alignment_records.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=read_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(all_reads)


# ------------------------------------------------------------
# Raw junction output
# ------------------------------------------------------------

junction_columns = [
    "evidence_source",
    "read_id",
    "contig",
    "intron_start1",
    "intron_end1",
    "intron_length_bp",
    "flag_reverse",
    "alignment_strand",
    "xs_tag",
    "mapq",
    "cigar",
]

with (outdir / "rna_splice_junction_records.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=junction_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(all_junctions)


# ------------------------------------------------------------
# Aggregate junction support
# ------------------------------------------------------------

junction_support: dict[
    tuple[str, int, int],
    dict[str, object],
] = {}

for junction in all_junctions:
    key = (
        str(junction["contig"]),
        int(junction["intron_start1"]),
        int(junction["intron_end1"]),
    )

    if key not in junction_support:
        junction_support[key] = {
            "contig": key[0],
            "intron_start1": key[1],
            "intron_end1": key[2],
            "intron_length_bp": key[2] - key[1] + 1,
            "star_support": 0,
            "isoseq_support": 0,
            "forward_flag_support": 0,
            "reverse_flag_support": 0,
            "xs_plus_support": 0,
            "xs_minus_support": 0,
            "classification": classify_interval(
                key[0],
                key[1],
                key[2],
            ),
        }

    row = junction_support[key]

    if junction["evidence_source"] == "STAR":
        row["star_support"] += 1
    elif junction["evidence_source"] == "ISOSEQ":
        row["isoseq_support"] += 1

    if junction["alignment_strand"] == "+":
        row["forward_flag_support"] += 1
    else:
        row["reverse_flag_support"] += 1

    if junction["xs_tag"] == "+":
        row["xs_plus_support"] += 1
    elif junction["xs_tag"] == "-":
        row["xs_minus_support"] += 1

junction_summary_rows = sorted(
    junction_support.values(),
    key=lambda row: (
        str(row["contig"]),
        int(row["intron_start1"]),
        int(row["intron_end1"]),
    ),
)

for row in junction_summary_rows:
    row["total_support"] = (
        int(row["star_support"])
        + int(row["isoseq_support"])
    )

junction_summary_rows.sort(
    key=lambda row: (
        -int(row["total_support"]),
        str(row["contig"]),
        int(row["intron_start1"]),
    )
)

junction_summary_columns = [
    "contig",
    "intron_start1",
    "intron_end1",
    "intron_length_bp",
    "total_support",
    "star_support",
    "isoseq_support",
    "forward_flag_support",
    "reverse_flag_support",
    "xs_plus_support",
    "xs_minus_support",
    "classification",
]

with (outdir / "rna_splice_junction_support.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=junction_summary_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(junction_summary_rows)


# ------------------------------------------------------------
# Iso-Seq exon chains
# ------------------------------------------------------------

chain_columns = [
    "evidence_source",
    "read_id",
    "contig",
    "alignment_strand",
    "xs_tag",
    "start1",
    "end1",
    "mapq",
    "cigar",
    "junction_count",
    "block_count",
    "exon_chain",
    "classification",
]

with (outdir / "isoseq_exon_chains.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=chain_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(isoseq_chains)


# ------------------------------------------------------------
# Collapse identical Iso-Seq exon chains
# ------------------------------------------------------------

chain_counter: Counter[
    tuple[str, str, str, str]
] = Counter()

for row in isoseq_chains:
    key = (
        str(row["contig"]),
        str(row["alignment_strand"]),
        str(row["exon_chain"]),
        str(row["classification"]),
    )
    chain_counter[key] += 1

collapsed_chain_rows = [
    {
        "contig": key[0],
        "alignment_strand": key[1],
        "exon_chain": key[2],
        "classification": key[3],
        "supporting_alignments": count,
        "block_count": (
            len(key[2].split(","))
            if key[2]
            else 0
        ),
    }
    for key, count in chain_counter.items()
]

collapsed_chain_rows.sort(
    key=lambda row: (
        -int(row["supporting_alignments"]),
        str(row["classification"]),
        str(row["exon_chain"]),
    )
)

with (outdir / "isoseq_exon_chain_support.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "contig",
            "alignment_strand",
            "classification",
            "block_count",
            "supporting_alignments",
            "exon_chain",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(collapsed_chain_rows)


# ------------------------------------------------------------
# Read-support counts by locus classification
# ------------------------------------------------------------

classification_counts: Counter[tuple[str, str]] = Counter()

for row in all_reads:
    classification_counts[
        (
            str(row["evidence_source"]),
            str(row["classification"]),
        )
    ] += 1

with (outdir / "rna_support_by_locus.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "evidence_source",
            "classification",
            "primary_mapq_passing_alignments",
        ]
    )

    for key in sorted(classification_counts):
        writer.writerow(
            [
                key[0],
                key[1],
                classification_counts[key],
            ]
        )


# ------------------------------------------------------------
# Depth summaries
# ------------------------------------------------------------

def load_depth(path: Path) -> dict[tuple[str, int], int]:
    depth: dict[tuple[str, int], int] = {}

    with path.open() as handle:
        for line in handle:
            if not line.strip():
                continue

            contig, position, value = line.rstrip("\n").split("\t")[:3]
            depth[(contig, int(position))] = int(value)

    return depth


star_depth = load_depth(star_depth_path)
isoseq_depth = load_depth(isoseq_depth_path)


def summarize_depth(
    depth: dict[tuple[str, int], int],
    contig: str,
    start1: int,
    end1: int,
) -> dict[str, float | int]:
    values = [
        depth.get((contig, position), 0)
        for position in range(start1, end1 + 1)
    ]

    length = len(values)
    covered = sum(value > 0 for value in values)
    total = sum(values)

    return {
        "length_bp": length,
        "covered_bases": covered,
        "covered_pct": (
            100.0 * covered / length
            if length
            else 0.0
        ),
        "mean_depth": (
            total / length
            if length
            else 0.0
        ),
        "max_depth": max(values) if values else 0,
    }


depth_intervals = [
    (
        "dsxB_sanger_primary",
        str(dsxb["contig"]),
        int(dsxb["start1"]),
        int(dsxb["end1"]),
    ),
    (
        "dsxA_structural_support_union",
        str(dsxa_sanger["contig"]),
        dsxa_start1,
        dsxa_end1,
    ),
    (
        "expanded_structural_curation_interval",
        str(curation["contig"]),
        int(curation["start1"]),
        int(curation["end1"]),
    ),
]

depth_rows: list[dict[str, object]] = []

for name, contig, start1, end1 in depth_intervals:
    for source, depth in (
        ("STAR", star_depth),
        ("ISOSEQ", isoseq_depth),
    ):
        summary = summarize_depth(
            depth,
            contig,
            start1,
            end1,
        )

        depth_rows.append(
            {
                "evidence_source": source,
                "interval_name": name,
                "contig": contig,
                "start1": start1,
                "end1": end1,
                **summary,
            }
        )

with (outdir / "rna_depth_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "evidence_source",
            "interval_name",
            "contig",
            "start1",
            "end1",
            "length_bp",
            "covered_bases",
            "covered_pct",
            "mean_depth",
            "max_depth",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(depth_rows)


# ------------------------------------------------------------
# Orientation summary
# ------------------------------------------------------------

orientation_counter: Counter[
    tuple[str, str, str]
] = Counter()

for row in all_reads:
    orientation_counter[
        (
            str(row["evidence_source"]),
            str(row["alignment_strand"]),
            str(row["xs_tag"]) or "NA",
        )
    ] += 1

with (outdir / "rna_orientation_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "evidence_source",
            "alignment_flag_strand",
            "xs_tag",
            "alignment_count",
        ]
    )

    for key in sorted(orientation_counter):
        writer.writerow(
            [
                key[0],
                key[1],
                key[2],
                orientation_counter[key],
            ]
        )


# ------------------------------------------------------------
# Human-readable findings
# ------------------------------------------------------------

star_split = sum(
    1 for row in star_reads
    if int(row["junction_count"]) > 0
)

isoseq_split = sum(
    1 for row in isoseq_reads
    if int(row["junction_count"]) > 0
)

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Zerene cesonia dsx RNA-evidence extraction\n"
        "==========================================\n\n"
    )

    handle.write(
        f"Expanded curation interval:\n"
        f"  {curation['contig']}:"
        f"{curation['start1']}-{curation['end1']}\n\n"
    )

    handle.write(
        "Primary MAPQ-passing alignments:\n"
        f"  STAR:   {len(star_reads)}\n"
        f"  IsoSeq: {len(isoseq_reads)}\n\n"
    )

    handle.write(
        "Splice-containing alignments:\n"
        f"  STAR:   {star_split}\n"
        f"  IsoSeq: {isoseq_split}\n\n"
    )

    handle.write(
        "Interpretation constraints:\n"
        "  - STAR read flags are not sufficient to establish biological "
        "transcript strand because the original library protocol remains "
        "unconfirmed.\n"
        "  - STAR XS tags, where present, represent splice-motif-derived "
        "orientation.\n"
        "  - Iso-Seq alignment strand is retained separately and will be "
        "evaluated together with exon-chain structure.\n"
        "  - Final dsxA/dsxB strand and exon models remain unresolved until "
        "junction and exon-chain tables are manually reviewed.\n"
    )
PY

# ----------------------------
# TOOL VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"

    printf 'samtools\t%s\t' "$SAMTOOLS"
    samtools --version | head -n 1

    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1
} > "$OUTDIR/tool_versions.tsv"

# ----------------------------
# RUN PARAMETERS
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "script_03_run=$(readlink -f "$SQ3_RUN")"
    echo "star_bam=$RNA_BAM"
    echo "isoseq_bam=$ISOSEQ_BAM"
    echo "region=$REGION"
    echo "threads=$THREADS"
    echo "minimum_mapq=$MIN_MAPQ"
    echo "star_locus_bam=$STAR_LOCUS_BAM"
    echo "isoseq_locus_bam=$ISOSEQ_LOCUS_BAM"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Alignment counts"
echo "============================================================"
column -t "$OUTDIR/alignment_count_summary.tsv"

echo
echo "============================================================"
echo "RNA support by locus"
echo "============================================================"
column -t "$OUTDIR/rna_support_by_locus.tsv"

echo
echo "============================================================"
echo "Depth summary"
echo "============================================================"
column -t "$OUTDIR/rna_depth_summary.tsv"

echo
echo "============================================================"
echo "Top splice junctions"
echo "============================================================"
column -t "$OUTDIR/rna_splice_junction_support.tsv" \
  | head -n 31

echo
echo "============================================================"
echo "Top Iso-Seq exon chains"
echo "============================================================"
column -t "$OUTDIR/isoseq_exon_chain_support.tsv" \
  | head -n 31

echo
echo "============================================================"
echo "Orientation summary"
echo "============================================================"
column -t "$OUTDIR/rna_orientation_summary.tsv"

echo
echo "Human-readable findings:"
cat "$OUTDIR/FINDINGS.txt"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

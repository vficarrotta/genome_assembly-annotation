#!/bin/bash
set -euo pipefail

# ============================================================
# 02_map_reference_dsx_proteins_to_zces.sh
#
# Purpose:
#   Map comparative Lepidoptera dsx protein evidence to the
#   Z. cesonia genome using miniprot.
#
# Query sets:
#   - confirmed Bombyx mori dsx protein
#   - strong Hmel1 dsx candidate
#   - C. eurytheme dsx candidate proteins
#   - C. croceus dsx candidate proteins
#
# Outputs:
#   - one miniprot GFF per reference set
#   - all mapped transcript models summarized as TSV
#   - mappings overlapping the known dsx tandem interval
#   - combined GFFs
#   - query checksums and sequence statistics
#   - tool versions and run parameters
#
# This script does not assign dsxA/dsxB identities.
# It records comparative protein support for later curation.
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

BM_DSX="/scratch/vzf0010/dsx_fasta_files/bm_dsx.faa"
HMEL_DSX="/scratch/vzf0010/dsx_fasta_files/Hmel1_dsx.faa"
CEU_DSX="/scratch/vzf0010/dsx_fasta_files/ceu_dsx_candidates.faa"
CCR_DSX="/scratch/vzf0010/dsx_fasta_files/ccr_dsx_candidates.faa"

# Coordinates confirmed and frozen by script 01.
TARGET_CONTIG="contig_9895_1"
TARGET_START1=116272
TARGET_END1=237068

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/02_reference_proteins_to_genome"

THREADS=8

MINIPROT="/home/vzf0010/apps/miniprot/bin/miniprot"
PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/02_map_reference_dsx_proteins_to_zces.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "02 — Map comparative dsx proteins to Z. cesonia"
echo "============================================================"
echo "Run ID:          $RUN_ID"
echo "Date:            $(date --iso-8601=seconds)"
echo "Host:            $(hostname)"
echo "Genome:          $ZC_GENOME"
echo "Target interval: ${TARGET_CONTIG}:${TARGET_START1}-${TARGET_END1}"
echo "Output:          $OUTDIR"
echo "Threads:         $THREADS"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

for path in \
    "$ZC_GENOME" \
    "$BM_DSX" \
    "$HMEL_DSX" \
    "$CEU_DSX" \
    "$CCR_DSX" \
    "$MINIPROT" \
    "$PYTHON"
do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

if [[ ! -x "$MINIPROT" ]]; then
    echo "ERROR: miniprot is not executable: $MINIPROT" >&2
    exit 1
fi

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python is not executable: $PYTHON" >&2
    exit 1
fi

# ----------------------------
# LOAD SEQKIT
# ----------------------------

module purge
module load seqkit/2.5.0

SEQKIT="$(command -v seqkit)"

if [[ -z "$SEQKIT" || ! -x "$SEQKIT" ]]; then
    echo "ERROR: SeqKit was not found after module loading." >&2
    exit 1
fi

# ----------------------------
# INPUT PROVENANCE
# ----------------------------

{
    echo -e "reference_set\tpath\tsha256\tnum_sequences\ttotal_aa"

    for item in \
        "bombyx_mori	$BM_DSX" \
        "heliconius_melpomene_Hmel1	$HMEL_DSX" \
        "colias_eurytheme	$CEU_DSX" \
        "colias_croceus	$CCR_DSX"
    do
        label="${item%%$'\t'*}"
        path="${item#*$'\t'}"

        checksum="$(sha256sum "$path" | awk '{print $1}')"

	read -r num_sequences total_aa < <(
	    awk '
	        /^>/ {
	            if (seen) {
	                count++
	                total += length_sum
	            }
	            seen = 1
	            length_sum = 0
	            next
	        }
	        {
	            gsub(/[[:space:]]/, "")
	            length_sum += length($0)
	        }
	        END {
	            if (seen) {
	                count++
	                total += length_sum
	            }
	            print count+0, total+0
	        }
	    ' "$path"
	)

        echo -e \
          "${label}\t${path}\t${checksum}\t${num_sequences}\t${total_aa}"
    done
} > "$OUTDIR/query_manifest.tsv"

{
    echo -e "role\tpath\tsha256"
    echo -e \
      "genome\t${ZC_GENOME}\t$(sha256sum "$ZC_GENOME" | awk '{print $1}')"
} > "$OUTDIR/genome_checksum.tsv"

# ----------------------------
# TOOL VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"

    printf 'miniprot\t%s\t' "$MINIPROT"
    "$MINIPROT" --version 2>&1 | head -n 1

    printf 'seqkit\t%s\t' "$SEQKIT"
    seqkit version 2>&1 | head -n 1

    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1
} > "$OUTDIR/tool_versions.tsv"

# ----------------------------
# MAP ONE REFERENCE SET
# ----------------------------

map_reference_set() {
    local label="$1"
    local proteins="$2"

    local gff="$OUTDIR/${label}.miniprot.gff"
    local stderr_log="$OUTDIR/${label}.miniprot.stderr.log"

    echo
    echo "============================================================"
    echo "Mapping: $label"
    echo "Queries: $proteins"
    echo "============================================================"

    "$MINIPROT" \
      -t "$THREADS" \
      --gff \
      "$ZC_GENOME" \
      "$proteins" \
      > "$gff" \
      2> "$stderr_log"

    if [[ ! -s "$gff" ]]; then
        echo "ERROR: miniprot output is empty for $label" >&2
        exit 1
    fi

    mapped_models=$(
        awk '
            $0 !~ /^#/ &&
            ($3=="mRNA" || $3=="transcript") {
                count += 1
            }
            END {
                print count+0
            }
        ' "$gff"
    )

    echo "Mapped transcript models: $mapped_models"
    echo "GFF: $gff"
}

map_reference_set \
  "bombyx_mori_dsx" \
  "$BM_DSX"

map_reference_set \
  "heliconius_melpomene_Hmel1_dsx" \
  "$HMEL_DSX"

map_reference_set \
  "colias_eurytheme_dsx_candidates" \
  "$CEU_DSX"

map_reference_set \
  "colias_croceus_dsx_candidates" \
  "$CCR_DSX"

# ----------------------------
# COMBINE GFF OUTPUTS
# ----------------------------

COMBINED_GFF="$OUTDIR/all_reference_dsx_miniprot.gff"

{
    for gff in \
        "$OUTDIR/bombyx_mori_dsx.miniprot.gff" \
        "$OUTDIR/heliconius_melpomene_Hmel1_dsx.miniprot.gff" \
        "$OUTDIR/colias_eurytheme_dsx_candidates.miniprot.gff" \
        "$OUTDIR/colias_croceus_dsx_candidates.miniprot.gff"
    do
        label="$(basename "$gff" .miniprot.gff)"

        echo "##reference_set=$label"

        awk -F'\t' -v OFS='\t' -v source_set="$label" '
            /^#/ {
                next
            }

            NF >= 9 {
                if ($9 == "." || $9 == "") {
                    $9 = "reference_set=" source_set
                } else {
                    $9 = $9 ";reference_set=" source_set
                }

                print $1,$2,$3,$4,$5,$6,$7,$8,$9
            }
        ' "$gff"
    done
} > "$COMBINED_GFF"
                
# ----------------------------
# SUMMARIZE MINIPROT MODELS
# ----------------------------

"$PYTHON" - \
    "$OUTDIR" \
    "$TARGET_CONTIG" \
    "$TARGET_START1" \
    "$TARGET_END1" <<'PY'
from __future__ import annotations

import csv
import re
import sys
from pathlib import Path


outdir = Path(sys.argv[1])
target_contig = sys.argv[2]
target_start1 = int(sys.argv[3])
target_end1 = int(sys.argv[4])

gff_files = sorted(outdir.glob("*.miniprot.gff"))

if not gff_files:
    raise SystemExit("No miniprot GFF files were found.")


def parse_attributes(text: str) -> dict[str, str]:
    attributes: dict[str, str] = {}

    for field in text.strip().strip(";").split(";"):
        if not field:
            continue

        if "=" in field:
            key, value = field.split("=", 1)
            attributes[key.strip()] = value.strip()

    return attributes


records: list[dict[str, object]] = []

for gff_path in gff_files:
    reference_set = gff_path.name.removesuffix(".miniprot.gff")

    with gff_path.open() as handle:
        for line_number, line in enumerate(handle, start=1):
            if not line.strip() or line.startswith("#"):
                continue

            fields = line.rstrip("\n").split("\t")
            if len(fields) != 9:
                continue

            seqid, source, feature, start, end, score, strand, phase, attrs = fields

            if feature not in {"mRNA", "transcript"}:
                continue

            start1 = int(start)
            end1 = int(end)
            attributes = parse_attributes(attrs)

            query_id = (
                attributes.get("Target")
                or attributes.get("Name")
                or attributes.get("ID")
                or ""
            )

            # Target may contain coordinates after the query identifier.
            if query_id:
                query_id = query_id.split()[0]

            overlap_bp = max(
                0,
                min(end1, target_end1) - max(start1, target_start1) + 1,
            )

            overlaps_target = (
                seqid == target_contig
                and start1 <= target_end1
                and end1 >= target_start1
            )

            records.append(
                {
                    "reference_set": reference_set,
                    "query_id": query_id,
                    "target_contig": seqid,
                    "start1": start1,
                    "end1": end1,
                    "span_bp": end1 - start1 + 1,
                    "strand": strand,
                    "score": score,
                    "overlaps_frozen_dsx_region": str(overlaps_target),
                    "overlap_bp": overlap_bp,
                    "model_id": attributes.get("ID", ""),
                    "attributes": attrs,
                    "source_gff": str(gff_path),
                    "line_number": line_number,
                }
            )

columns = [
    "reference_set",
    "query_id",
    "target_contig",
    "start1",
    "end1",
    "span_bp",
    "strand",
    "score",
    "overlaps_frozen_dsx_region",
    "overlap_bp",
    "model_id",
    "attributes",
    "source_gff",
    "line_number",
]

all_summary = outdir / "all_reference_protein_mappings.tsv"
target_summary = outdir / "target_region_reference_protein_mappings.tsv"

with all_summary.open("w", newline="") as handle:
    writer = csv.DictWriter(handle, fieldnames=columns, delimiter="\t")
    writer.writeheader()
    writer.writerows(records)

target_records = [
    record
    for record in records
    if record["overlaps_frozen_dsx_region"] == "True"
]

with target_summary.open("w", newline="") as handle:
    writer = csv.DictWriter(handle, fieldnames=columns, delimiter="\t")
    writer.writeheader()
    writer.writerows(target_records)

# A compact count table by reference set.
sets = sorted({str(record["reference_set"]) for record in records})

with (outdir / "reference_mapping_counts.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "reference_set",
            "all_mapped_models",
            "models_overlapping_frozen_dsx_region",
        ]
    )

    for reference_set in sets:
        all_count = sum(
            record["reference_set"] == reference_set
            for record in records
        )
        target_count = sum(
            record["reference_set"] == reference_set
            and record["overlaps_frozen_dsx_region"] == "True"
            for record in records
        )

        writer.writerow([reference_set, all_count, target_count])

# Fail only if no comparative model overlaps the known locus.
if not target_records:
    raise SystemExit(
        "No comparative protein mappings overlap the frozen dsx interval."
    )
PY

# ----------------------------
# FILTER FULL GFF FEATURES TO TARGET INTERVAL
# ----------------------------

TARGET_GFF="$OUTDIR/target_region_reference_dsx_miniprot.gff"

awk -F'\t' -v OFS='\t' \
  -v chr="$TARGET_CONTIG" \
  -v start="$TARGET_START1" \
  -v end="$TARGET_END1" '
    /^#/ {
        next
    }

    $1==chr && $4<=end && $5>=start {
        print
    }
' "$COMBINED_GFF" \
  > "$TARGET_GFF"

if [[ ! -s "$TARGET_GFF" ]]; then
    echo "ERROR: target-region GFF is empty." >&2
    exit 1
fi

# ----------------------------
# RUN PARAMETERS
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "genome=$ZC_GENOME"
    echo "target_contig=$TARGET_CONTIG"
    echo "target_start1=$TARGET_START1"
    echo "target_end1=$TARGET_END1"
    echo "threads=$THREADS"
    echo "miniprot=$MINIPROT"
    echo "bombyx_query=$BM_DSX"
    echo "hmel_query=$HMEL_DSX"
    echo "ceu_queries=$CEU_DSX"
    echo "ccr_queries=$CCR_DSX"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Reference mapping counts"
echo "============================================================"
column -t "$OUTDIR/reference_mapping_counts.tsv"

echo
echo "============================================================"
echo "Mappings overlapping frozen dsx interval"
echo "============================================================"
column -t "$OUTDIR/target_region_reference_protein_mappings.tsv"

echo
echo "Target-region GFF:"
ls -lh "$TARGET_GFF"

echo
echo "Combined GFF:"
ls -lh "$COMBINED_GFF"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

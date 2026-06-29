#!/bin/bash
set -euo pipefail

# ============================================================
# 03_summarize_dsx_mapping_evidence.sh
#
# Purpose:
#   Combine the frozen outputs from:
#
#     01_map_sanger_dsx_to_genome.sh
#     02_map_reference_dsx_proteins_to_zces.sh
#
#   into one auditable coordinate-level summary.
#
# This script:
#   - verifies both upstream runs are frozen and successful
#   - copies their key input checksums and run metadata
#   - summarizes Sanger-supported dsxA and dsxB coordinates
#   - summarizes comparative protein-supported models
#   - extracts miniprot CDS coordinates
#   - distinguishes the compact dsxB locus from dsxA support
#   - calculates the expanded structural-curation interval
#   - records the unresolved orientation discrepancy
#   - creates BED files for downstream RNA extraction
#
# This script does NOT:
#   - alter the BRAKER annotation
#   - infer final exon structures
#   - assign a final transcriptional strand
#   - generate curated gene models
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ1_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/01_sanger_to_genome/latest"
SQ2_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/02_reference_proteins_to_genome/latest"

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"
ZC_GFF3="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.gff3"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/03_mapping_evidence_summary"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

# Extra flanking sequence beyond the union of all evidence.
CURATION_FLANK=20000

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/03_summarize_dsx_mapping_evidence.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "03 — Summarize dsx mapping evidence"
echo "============================================================"
echo "Run ID:          $RUN_ID"
echo "Date:            $(date --iso-8601=seconds)"
echo "Host:            $(hostname)"
echo "Script 01 run:   $SQ1_RUN"
echo "Script 02 run:   $SQ2_RUN"
echo "Genome:          $ZC_GENOME"
echo "BRAKER GFF3:     $ZC_GFF3"
echo "Curation flank:  $CURATION_FLANK bp"
echo "Output:          $OUTDIR"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ1_RUN/STATUS.txt"
    "$SQ1_RUN/primary_alignment_summary.tsv"
    "$SQ1_RUN/tandem_arrangement_summary.tsv"
    "$SQ1_RUN/combined_region_coordinates.tsv"
    "$SQ1_RUN/input_checksums.tsv"
    "$SQ1_RUN/run_parameters.txt"

    "$SQ2_RUN/STATUS.txt"
    "$SQ2_RUN/target_region_reference_protein_mappings.tsv"
    "$SQ2_RUN/target_region_reference_dsx_miniprot.gff"
    "$SQ2_RUN/query_manifest.tsv"
    "$SQ2_RUN/run_parameters.txt"

    "$ZC_GENOME"
    "$ZC_GFF3"
    "$PYTHON"
)

for path in "${required_files[@]}"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

if ! grep -q '^STATUS=FROZEN$' "$SQ1_RUN/STATUS.txt"; then
    echo "ERROR: script 01 latest run is not marked FROZEN." >&2
    exit 1
fi

if ! grep -q '^RESULT=PASS$' "$SQ1_RUN/STATUS.txt"; then
    echo "ERROR: script 01 latest run is not marked PASS." >&2
    exit 1
fi

if ! grep -q '^STATUS=FROZEN$' "$SQ2_RUN/STATUS.txt"; then
    echo "ERROR: script 02 latest run is not marked FROZEN." >&2
    exit 1
fi

if ! grep -q '^RESULT=PASS$' "$SQ2_RUN/STATUS.txt"; then
    echo "ERROR: script 02 latest run is not marked PASS." >&2
    exit 1
fi

# ----------------------------
# PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "sq1_primary_summary	$SQ1_RUN/primary_alignment_summary.tsv" \
        "sq1_tandem_summary	$SQ1_RUN/tandem_arrangement_summary.tsv" \
        "sq1_region_summary	$SQ1_RUN/combined_region_coordinates.tsv" \
        "sq2_mapping_summary	$SQ2_RUN/target_region_reference_protein_mappings.tsv" \
        "sq2_target_gff	$SQ2_RUN/target_region_reference_dsx_miniprot.gff" \
        "genome	$ZC_GENOME" \
        "braker_gff3	$ZC_GFF3"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

cp "$SQ1_RUN/STATUS.txt" "$OUTDIR/01_STATUS.txt"
cp "$SQ2_RUN/STATUS.txt" "$OUTDIR/02_STATUS.txt"

# ----------------------------
# BUILD THE EVIDENCE SUMMARY
# ----------------------------

"$PYTHON" - \
    "$SQ1_RUN/primary_alignment_summary.tsv" \
    "$SQ1_RUN/tandem_arrangement_summary.tsv" \
    "$SQ2_RUN/target_region_reference_protein_mappings.tsv" \
    "$SQ2_RUN/target_region_reference_dsx_miniprot.gff" \
    "$ZC_GFF3" \
    "$OUTDIR" \
    "$CURATION_FLANK" <<'PY'
from __future__ import annotations

import csv
import sys
from collections import Counter, defaultdict
from pathlib import Path


sanger_summary_path = Path(sys.argv[1])
tandem_summary_path = Path(sys.argv[2])
protein_summary_path = Path(sys.argv[3])
protein_gff_path = Path(sys.argv[4])
braker_gff_path = Path(sys.argv[5])
outdir = Path(sys.argv[6])
curation_flank = int(sys.argv[7])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def parse_gff_attributes(text: str) -> dict[str, str]:
    attributes: dict[str, str] = {}

    for item in text.strip().strip(";").split(";"):
        if not item:
            continue
        if "=" in item:
            key, value = item.split("=", 1)
            attributes[key.strip()] = value.strip()

    return attributes


sanger_records = read_tsv(sanger_summary_path)
tandem_records = read_tsv(tandem_summary_path)
protein_records = read_tsv(protein_summary_path)

if len(sanger_records) != 2:
    raise RuntimeError(
        f"Expected exactly two Sanger primary mappings, found {len(sanger_records)}"
    )

sanger_by_label = {
    record["label"]: record
    for record in sanger_records
}

for required_label in ("dsxA", "dsxB"):
    if required_label not in sanger_by_label:
        raise RuntimeError(f"Missing Sanger mapping for {required_label}")

target_contigs = {
    record["target_id"]
    for record in sanger_records
}

if len(target_contigs) != 1:
    raise RuntimeError(
        "Sanger mappings are not on one target contig: "
        + ", ".join(sorted(target_contigs))
    )

target_contig = next(iter(target_contigs))
target_length = int(sanger_records[0]["target_length"])

# ------------------------------------------------------------
# Parse exon/CDS evidence from miniprot
# ------------------------------------------------------------

protein_models: dict[
    tuple[str, str],
    dict[str, object],
] = {}

current_reference_set = ""

with protein_gff_path.open() as handle:
    for line_number, line in enumerate(handle, start=1):
        if not line.strip():
            continue

        if line.startswith("##reference_set="):
            current_reference_set = line.rstrip("\n").split("=", 1)[1]
            continue

        if line.startswith("#"):
            continue

        fields = line.rstrip("\n").split("\t")
        if len(fields) != 9:
            continue

        seqid, source, feature, start, end, score, strand, phase, attrs = fields
        attributes = parse_gff_attributes(attrs)

        reference_set = (
            attributes.get("reference_set")
            or current_reference_set
            or "unknown"
        )

        if feature in {"mRNA", "transcript"}:
            model_id = attributes.get("ID", "")
            query_id = attributes.get("Target", "").split()[0]

            key = (reference_set, model_id)
            protein_models[key] = {
                "reference_set": reference_set,
                "model_id": model_id,
                "query_id": query_id,
                "contig": seqid,
                "model_start1": int(start),
                "model_end1": int(end),
                "strand": strand,
                "score": score,
                "identity": attributes.get("Identity", ""),
                "positive": attributes.get("Positive", ""),
                "cds_segments": [],
                "source_line": line_number,
            }

        elif feature == "CDS":
            parent = attributes.get("Parent", "")
            key = (reference_set, parent)

            if key not in protein_models:
                protein_models[key] = {
                    "reference_set": reference_set,
                    "model_id": parent,
                    "query_id": attributes.get("Target", "").split()[0],
                    "contig": seqid,
                    "model_start1": int(start),
                    "model_end1": int(end),
                    "strand": strand,
                    "score": "",
                    "identity": attributes.get("Identity", ""),
                    "positive": "",
                    "cds_segments": [],
                    "source_line": line_number,
                }

            protein_models[key]["cds_segments"].append(
                {
                    "start1": int(start),
                    "end1": int(end),
                    "strand": strand,
                    "phase": phase,
                    "score": score,
                    "target": attributes.get("Target", ""),
                    "identity": attributes.get("Identity", ""),
                }
            )


# ------------------------------------------------------------
# Write model-level and CDS-level summaries
# ------------------------------------------------------------

model_rows: list[dict[str, object]] = []
cds_rows: list[dict[str, object]] = []

for model in protein_models.values():
    cds_segments = sorted(
        model["cds_segments"],
        key=lambda segment: int(segment["start1"]),
    )

    if cds_segments:
        cds_start1 = min(int(segment["start1"]) for segment in cds_segments)
        cds_end1 = max(int(segment["end1"]) for segment in cds_segments)
    else:
        cds_start1 = ""
        cds_end1 = ""

    model_rows.append(
        {
            "reference_set": model["reference_set"],
            "query_id": model["query_id"],
            "model_id": model["model_id"],
            "contig": model["contig"],
            "model_start1": model["model_start1"],
            "model_end1": model["model_end1"],
            "model_span_bp": (
                int(model["model_end1"]) - int(model["model_start1"]) + 1
            ),
            "strand": model["strand"],
            "score": model["score"],
            "identity": model["identity"],
            "positive": model["positive"],
            "cds_segment_count": len(cds_segments),
            "cds_start1": cds_start1,
            "cds_end1": cds_end1,
        }
    )

    for index, segment in enumerate(cds_segments, start=1):
        cds_rows.append(
            {
                "reference_set": model["reference_set"],
                "query_id": model["query_id"],
                "model_id": model["model_id"],
                "cds_index_genomic_order": index,
                "contig": model["contig"],
                "start1": segment["start1"],
                "end1": segment["end1"],
                "length_bp": (
                    int(segment["end1"]) - int(segment["start1"]) + 1
                ),
                "strand": segment["strand"],
                "phase": segment["phase"],
                "score": segment["score"],
                "target": segment["target"],
                "identity": segment["identity"],
            }
        )

model_rows.sort(
    key=lambda row: (
        str(row["reference_set"]),
        int(row["model_start1"]),
        int(row["model_end1"]),
    )
)

cds_rows.sort(
    key=lambda row: (
        str(row["reference_set"]),
        str(row["model_id"]),
        int(row["start1"]),
    )
)

model_columns = [
    "reference_set",
    "query_id",
    "model_id",
    "contig",
    "model_start1",
    "model_end1",
    "model_span_bp",
    "strand",
    "score",
    "identity",
    "positive",
    "cds_segment_count",
    "cds_start1",
    "cds_end1",
]

with (outdir / "comparative_protein_model_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=model_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(model_rows)

cds_columns = [
    "reference_set",
    "query_id",
    "model_id",
    "cds_index_genomic_order",
    "contig",
    "start1",
    "end1",
    "length_bp",
    "strand",
    "phase",
    "score",
    "target",
    "identity",
]

with (outdir / "comparative_protein_cds_segments.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=cds_columns,
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(cds_rows)


# ------------------------------------------------------------
# Define evidence intervals
# ------------------------------------------------------------

dsxa = sanger_by_label["dsxA"]
dsxb = sanger_by_label["dsxB"]

sanger_union_start1 = min(
    int(record["target_start1"])
    for record in sanger_records
)
sanger_union_end1 = max(
    int(record["target_end1"])
    for record in sanger_records
)

protein_starts = [
    int(row["model_start1"])
    for row in model_rows
    if row["contig"] == target_contig
]

protein_ends = [
    int(row["model_end1"])
    for row in model_rows
    if row["contig"] == target_contig
]

if not protein_starts or not protein_ends:
    raise RuntimeError(
        f"No comparative protein models were found on {target_contig}"
    )

protein_union_start1 = min(protein_starts)
protein_union_end1 = max(protein_ends)

all_evidence_start1 = min(sanger_union_start1, protein_union_start1)
all_evidence_end1 = max(sanger_union_end1, protein_union_end1)

curation_start1 = max(1, all_evidence_start1 - curation_flank)
curation_end1 = min(target_length, all_evidence_end1 + curation_flank)

interval_rows = [
    {
        "interval_name": "dsxB_sanger_primary",
        "contig": target_contig,
        "start1": int(dsxb["target_start1"]),
        "end1": int(dsxb["target_end1"]),
        "strand": dsxb["strand"],
        "evidence_type": "same_species_sanger_cdna",
    },
    {
        "interval_name": "dsxA_sanger_primary",
        "contig": target_contig,
        "start1": int(dsxa["target_start1"]),
        "end1": int(dsxa["target_end1"]),
        "strand": dsxa["strand"],
        "evidence_type": "same_species_sanger_cdna",
    },
    {
        "interval_name": "sanger_evidence_union",
        "contig": target_contig,
        "start1": sanger_union_start1,
        "end1": sanger_union_end1,
        "strand": "unresolved",
        "evidence_type": "same_species_sanger_union",
    },
    {
        "interval_name": "comparative_protein_union",
        "contig": target_contig,
        "start1": protein_union_start1,
        "end1": protein_union_end1,
        "strand": "unresolved",
        "evidence_type": "cross_species_miniprot_union",
    },
    {
        "interval_name": "all_mapping_evidence_union",
        "contig": target_contig,
        "start1": all_evidence_start1,
        "end1": all_evidence_end1,
        "strand": "unresolved",
        "evidence_type": "combined_mapping_union",
    },
    {
        "interval_name": "expanded_structural_curation_interval",
        "contig": target_contig,
        "start1": curation_start1,
        "end1": curation_end1,
        "strand": "unresolved",
        "evidence_type": f"combined_union_plus_{curation_flank}bp_flanks",
    },
]

with (outdir / "dsx_evidence_intervals.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "interval_name",
            "contig",
            "start1",
            "end1",
            "strand",
            "evidence_type",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(interval_rows)


# ------------------------------------------------------------
# Create BED intervals
# ------------------------------------------------------------

with (outdir / "expanded_structural_curation_interval.bed").open(
    "w"
) as handle:
    handle.write(
        "\t".join(
            [
                target_contig,
                str(curation_start1 - 1),
                str(curation_end1),
                "zces_dsx_expanded_structural_curation_interval",
                ".",
                ".",
            ]
        )
        + "\n"
    )

with (outdir / "all_dsx_evidence_intervals.bed").open("w") as handle:
    for row in interval_rows:
        handle.write(
            "\t".join(
                [
                    str(row["contig"]),
                    str(int(row["start1"]) - 1),
                    str(row["end1"]),
                    str(row["interval_name"]),
                    ".",
                    (
                        str(row["strand"])
                        if row["strand"] in {"+", "-"}
                        else "."
                    ),
                ]
            )
            + "\n"
        )


# ------------------------------------------------------------
# Check overlap with BRAKER gene models
# ------------------------------------------------------------

braker_genes: list[dict[str, object]] = []

with braker_gff_path.open() as handle:
    for line in handle:
        if not line.strip() or line.startswith("#"):
            continue

        fields = line.rstrip("\n").split("\t")
        if len(fields) != 9 or fields[2] != "gene":
            continue

        seqid, source, feature, start, end, score, strand, phase, attrs = fields
        start1 = int(start)
        end1 = int(end)

        if (
            seqid == target_contig
            and start1 <= curation_end1
            and end1 >= curation_start1
        ):
            braker_genes.append(
                {
                    "contig": seqid,
                    "start1": start1,
                    "end1": end1,
                    "strand": strand,
                    "source": source,
                    "attributes": attrs,
                }
            )

with (outdir / "braker_genes_overlapping_curation_interval.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "contig",
            "start1",
            "end1",
            "strand",
            "source",
            "attributes",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(braker_genes)


# ------------------------------------------------------------
# Orientation assessment
# ------------------------------------------------------------

sanger_strands = Counter(
    record["strand"]
    for record in sanger_records
)

protein_strands = Counter(
    str(row["strand"])
    for row in model_rows
    if row["contig"] == target_contig
)

orientation_rows = [
    {
        "evidence_source": "same_species_sanger_cdna",
        "observed_strands": ",".join(
            f"{strand}:{count}"
            for strand, count in sorted(sanger_strands.items())
        ),
        "interpretation": (
            "Sequence records align on the minus strand, but FASTA query "
            "orientation may be reverse-complemented relative to coding sense."
        ),
    },
    {
        "evidence_source": "comparative_protein_miniprot",
        "observed_strands": ",".join(
            f"{strand}:{count}"
            for strand, count in sorted(protein_strands.items())
        ),
        "interpretation": (
            "Protein-to-genome models align on the plus strand. Protein "
            "queries have no intrinsic nucleotide orientation."
        ),
    },
    {
        "evidence_source": "current_structural_conclusion",
        "observed_strands": "unresolved",
        "interpretation": (
            "Do not assign the final gene strand until RNA splice-junction "
            "orientation and transcript reconstruction are reviewed."
        ),
    },
]

with (outdir / "orientation_assessment.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "evidence_source",
            "observed_strands",
            "interpretation",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(orientation_rows)


# ------------------------------------------------------------
# High-level audit summary
# ------------------------------------------------------------

unique_queries = sorted(
    {
        str(row["query_id"])
        for row in model_rows
        if row["query_id"]
    }
)

summary_rows = [
    ("target_contig", target_contig),
    ("target_contig_length", target_length),
    ("dsxB_sanger_start1", dsxb["target_start1"]),
    ("dsxB_sanger_end1", dsxb["target_end1"]),
    ("dsxB_sanger_strand", dsxb["strand"]),
    ("dsxA_sanger_start1", dsxa["target_start1"]),
    ("dsxA_sanger_end1", dsxa["target_end1"]),
    ("dsxA_sanger_strand", dsxa["strand"]),
    ("comparative_protein_model_count", len(model_rows)),
    ("comparative_query_count", len(unique_queries)),
    ("comparative_protein_union_start1", protein_union_start1),
    ("comparative_protein_union_end1", protein_union_end1),
    ("all_evidence_union_start1", all_evidence_start1),
    ("all_evidence_union_end1", all_evidence_end1),
    ("expanded_curation_start1", curation_start1),
    ("expanded_curation_end1", curation_end1),
    ("curation_flank_bp", curation_flank),
    ("braker_gene_count_in_curation_interval", len(braker_genes)),
    (
        "orientation_status",
        "unresolved_pending_RNA_splice_junction_evidence",
    ),
]

with (outdir / "dsx_mapping_evidence_audit.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(["metric", "value"])
    writer.writerows(summary_rows)


# ------------------------------------------------------------
# Human-readable findings
# ------------------------------------------------------------

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Zerene cesonia dsx mapping evidence summary\n"
        "===========================================\n\n"
    )
    handle.write(
        f"Target contig: {target_contig}\n"
        f"Contig length: {target_length:,} bp\n\n"
    )
    handle.write(
        "Same-species Sanger/cDNA evidence:\n"
        f"  dsxB: {target_contig}:"
        f"{dsxb['target_start1']}-{dsxb['target_end1']} "
        f"({dsxb['strand']})\n"
        f"  dsxA: {target_contig}:"
        f"{dsxa['target_start1']}-{dsxa['target_end1']} "
        f"({dsxa['strand']})\n\n"
    )
    handle.write(
        "Comparative protein evidence:\n"
        f"  Models: {len(model_rows)}\n"
        f"  Queries: {len(unique_queries)}\n"
        f"  Union: {target_contig}:"
        f"{protein_union_start1}-{protein_union_end1}\n\n"
    )
    handle.write(
        "Expanded structural-curation interval:\n"
        f"  {target_contig}:{curation_start1}-{curation_end1}\n\n"
    )
    handle.write(
        "Current interpretation:\n"
        "  - Comparative full-length dsx proteins support the dsxA side.\n"
        "  - No comparative full-length protein model supports the compact "
        "dsxB interval.\n"
        "  - dsxB remains supported primarily by same-species Sanger/cDNA "
        "evidence.\n"
        "  - Final transcriptional orientation remains unresolved because "
        "Sanger nucleotide mappings and protein-to-genome mappings report "
        "opposite genomic strands.\n"
        "  - RNA splice-junction evidence is required before final model "
        "construction.\n"
    )
PY

# ----------------------------
# EXTRACT EXPANDED CURATION REGION
# ----------------------------

module purge
module load gcc/4.8.5
module load samtools/1.20

SAMTOOLS="$(command -v samtools)"

if [[ -z "$SAMTOOLS" || ! -x "$SAMTOOLS" ]]; then
    echo "ERROR: samtools was not found after module loading." >&2
    exit 1
fi

if [[ ! -s "${ZC_GENOME}.fai" ]]; then
    samtools faidx "$ZC_GENOME"
fi

read -r CURATION_CONTIG CURATION_START1 CURATION_END1 < <(
    awk -F'\t' '
        NR > 1 &&
        $1 == "expanded_structural_curation_interval" {
            print $2, $3, $4
        }
    ' "$OUTDIR/dsx_evidence_intervals.tsv"
)

if [[ -z "${CURATION_CONTIG:-}" ]]; then
    echo "ERROR: failed to recover expanded curation coordinates." >&2
    exit 1
fi

CURATION_FASTA="$OUTDIR/zces_dsx_expanded_structural_curation_interval.fasta"

samtools faidx \
    "$ZC_GENOME" \
    "${CURATION_CONTIG}:${CURATION_START1}-${CURATION_END1}" \
    > "$CURATION_FASTA"

test -s "$CURATION_FASTA"

# ----------------------------
# RUN PARAMETERS AND VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"
    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1

    printf 'samtools\t%s\t' "$SAMTOOLS"
    samtools --version | head -n 1
} > "$OUTDIR/tool_versions.tsv"

{
    echo "run_id=$RUN_ID"
    echo "script_01_run=$(readlink -f "$SQ1_RUN")"
    echo "script_02_run=$(readlink -f "$SQ2_RUN")"
    echo "genome=$ZC_GENOME"
    echo "braker_gff3=$ZC_GFF3"
    echo "curation_flank_bp=$CURATION_FLANK"
    echo "expanded_curation_fasta=$CURATION_FASTA"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Mapping evidence audit"
echo "============================================================"
column -t "$OUTDIR/dsx_mapping_evidence_audit.tsv"

echo
echo "============================================================"
echo "Evidence intervals"
echo "============================================================"
column -t "$OUTDIR/dsx_evidence_intervals.tsv"

echo
echo "============================================================"
echo "Orientation assessment"
echo "============================================================"
column -t "$OUTDIR/orientation_assessment.tsv"

echo
echo "============================================================"
echo "Comparative protein models"
echo "============================================================"
column -t "$OUTDIR/comparative_protein_model_summary.tsv"

echo
echo "============================================================"
echo "BRAKER genes in expanded curation interval"
echo "============================================================"
column -t "$OUTDIR/braker_genes_overlapping_curation_interval.tsv"

echo
echo "Expanded curation FASTA:"
ls -lh "$CURATION_FASTA"

echo
echo "Human-readable findings:"
cat "$OUTDIR/FINDINGS.txt"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

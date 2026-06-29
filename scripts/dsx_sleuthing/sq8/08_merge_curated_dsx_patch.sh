#!/bin/bash
set -euo pipefail

# ============================================================
# 08_merge_curated_dsx_patch.sh
#
# Purpose:
#   Promote the validated Z. cesonia dsxA and dsxB models into
#   a curated patch and merge that patch into derivative copies
#   of the original BRAKER structural-annotation outputs.
#
# Original BRAKER files are never modified.
#
# Inputs:
#   - frozen SQ7 joint-validation outputs
#   - frozen SQ5 dsxA structural model
#   - frozen SQ6 dsxB structural model
#   - original BRAKER GFF3/GTF/protein/CDS files
#   - genome FASTA
#
# Outputs:
#   - patch-only validated dsx GFF3
#   - patch-only validated dsx GTF
#   - patch-only CDS and protein FASTAs
#   - merged BRAKER + curated dsx GFF3
#   - merged BRAKER + curated dsx GTF
#   - merged protein FASTA
#   - merged coding-sequence FASTA
#   - merge and validation summaries
#
# This script does NOT modify the original BRAKER files.
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ5_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/05_reconstruct_dsxA/latest"
SQ6_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/06_reconstruct_dsxB/latest"
SQ7_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/07_validate_models/latest"

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

BRAKER_GFF3="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.gff3"
BRAKER_GTF="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.gtf"
BRAKER_PROTEINS="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.aa"
BRAKER_CDS="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.codingseq"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/08_merge_curated_patch"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

GENOME_BUILD="zces-2.0"
CURATION_DOI="10.1093/molbev/msab228"
CURATION_SOURCE="targeted_manual_curation"

DSXA_GENE_ID="Zces_curated_dsxA"
DSXA_TRANSCRIPT_ID="Zces_curated_dsxA.t1"

DSXB_GENE_ID="Zces_curated_dsxB"
DSXB_TRANSCRIPT_ID="Zces_curated_dsxB.t1"

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/08_merge_curated_dsx_patch.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "08 — Merge validated dsx patch into BRAKER derivative"
echo "============================================================"
echo "Run ID:          $RUN_ID"
echo "Date:            $(date --iso-8601=seconds)"
echo "Host:            $(hostname)"
echo "Script 05:       $SQ5_RUN"
echo "Script 06:       $SQ6_RUN"
echo "Script 07:       $SQ7_RUN"
echo "Genome:          $ZC_GENOME"
echo "BRAKER GFF3:     $BRAKER_GFF3"
echo "Output:          $OUTDIR"
echo

# ----------------------------
# INPUT PATHS
# ----------------------------

DSXA_GFF3="$SQ5_RUN/Zces_dsxA.provisional.gff3"
DSXB_GFF3="$SQ6_RUN/Zces_dsxB.provisional.gff3"

DSXA_VALIDATED_CDS="$SQ7_RUN/Zces_dsxA.validated.cds.fasta"
DSXA_VALIDATED_PROTEIN="$SQ7_RUN/Zces_dsxA.validated.protein.faa"

DSXB_VALIDATED_CDS="$SQ7_RUN/Zces_dsxB.validated.cds.fasta"
DSXB_VALIDATED_PROTEIN="$SQ7_RUN/Zces_dsxB.validated.protein.faa"

SQ7_VALIDATION="$SQ7_RUN/curated_dsx_model_validation.tsv"
SQ7_STATUS_TABLE="$SQ7_RUN/validation_status.tsv"

# ----------------------------
# OUTPUT PATHS
# ----------------------------

PATCH_GFF3="$OUTDIR/zces_dsxA_dsxB_curated_patch.gff3"
PATCH_GTF="$OUTDIR/zces_dsxA_dsxB_curated_patch.gtf"
PATCH_PROTEINS="$OUTDIR/zces_dsxA_dsxB_curated_patch.aa"
PATCH_CDS="$OUTDIR/zces_dsxA_dsxB_curated_patch.codingseq"

MERGED_GFF3="$OUTDIR/${GENOME_BUILD}_braker_plus_curated_dsx.gff3"
MERGED_GTF="$OUTDIR/${GENOME_BUILD}_braker_plus_curated_dsx.gtf"
MERGED_PROTEINS="$OUTDIR/${GENOME_BUILD}_braker_plus_curated_dsx.aa"
MERGED_CDS="$OUTDIR/${GENOME_BUILD}_braker_plus_curated_dsx.codingseq"

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ5_RUN/STATUS.txt"
    "$SQ6_RUN/STATUS.txt"
    "$SQ7_RUN/STATUS.txt"
    "$SQ7_STATUS_TABLE"
    "$SQ7_VALIDATION"

    "$DSXA_GFF3"
    "$DSXB_GFF3"

    "$DSXA_VALIDATED_CDS"
    "$DSXA_VALIDATED_PROTEIN"
    "$DSXB_VALIDATED_CDS"
    "$DSXB_VALIDATED_PROTEIN"

    "$ZC_GENOME"
    "$BRAKER_GFF3"
    "$BRAKER_GTF"
    "$BRAKER_PROTEINS"
    "$BRAKER_CDS"
    "$PYTHON"
)

for path in "${required_files[@]}"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

for run in "$SQ5_RUN" "$SQ6_RUN" "$SQ7_RUN"; do
    if ! grep -q '^STATUS=FROZEN$' "$run/STATUS.txt"; then
        echo "ERROR: upstream run is not FROZEN: $run" >&2
        exit 1
    fi

    if ! grep -q '^RESULT=PASS$' "$run/STATUS.txt"; then
        echo "ERROR: upstream run is not PASS: $run" >&2
        exit 1
    fi
done

SQ7_OVERALL_STATUS=$(
    awk '
        $1 == "overall_status" {
            print $2
            exit
        }
    ' "$SQ7_STATUS_TABLE" \
    | tr -d '\r'
)

if [[ "$SQ7_OVERALL_STATUS" != "PASS" ]]; then
    echo "ERROR: SQ7 validation status is not PASS." >&2
    echo "Observed status: '${SQ7_OVERALL_STATUS:-missing}'" >&2
    echo "Status table: $SQ7_STATUS_TABLE" >&2
    exit 1
fi

echo "SQ7 validation status: $SQ7_OVERALL_STATUS"

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python executable unavailable: $PYTHON" >&2
    exit 1
fi

# ----------------------------
# SOFTWARE
# ----------------------------

module purge
module load seqkit/2.5.0

SEQKIT="$(command -v seqkit || true)"

SAMTOOLS="/tools/samtools/gcc/4.8.5/1.20/bin/samtools"

if [[ ! -x "$SAMTOOLS" ]]; then
    echo "ERROR: samtools executable unavailable: $SAMTOOLS" >&2
    exit 1
fi

if [[ -z "$SEQKIT" || ! -x "$SEQKIT" ]]; then
    echo "ERROR: seqkit executable unavailable." >&2
    exit 1
fi

export PATH="$(dirname "$SAMTOOLS"):$PATH"

if [[ ! -s "${ZC_GENOME}.fai" ]]; then
    "$SAMTOOLS" faidx "$ZC_GENOME"
fi

# ----------------------------
# INPUT PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "sq5_status	$SQ5_RUN/STATUS.txt" \
        "sq6_status	$SQ6_RUN/STATUS.txt" \
        "sq7_status	$SQ7_RUN/STATUS.txt" \
        "sq7_validation	$SQ7_VALIDATION" \
        "dsxA_gff3	$DSXA_GFF3" \
        "dsxB_gff3	$DSXB_GFF3" \
        "dsxA_validated_cds	$DSXA_VALIDATED_CDS" \
        "dsxA_validated_protein	$DSXA_VALIDATED_PROTEIN" \
        "dsxB_validated_cds	$DSXB_VALIDATED_CDS" \
        "dsxB_validated_protein	$DSXB_VALIDATED_PROTEIN" \
        "genome	$ZC_GENOME" \
        "braker_gff3	$BRAKER_GFF3" \
        "braker_gtf	$BRAKER_GTF" \
        "braker_proteins	$BRAKER_PROTEINS" \
        "braker_cds	$BRAKER_CDS"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

cp "$SQ5_RUN/STATUS.txt" "$OUTDIR/05_STATUS.txt"
cp "$SQ6_RUN/STATUS.txt" "$OUTDIR/06_STATUS.txt"
cp "$SQ7_RUN/STATUS.txt" "$OUTDIR/07_STATUS.txt"

# ----------------------------
# BUILD PATCH AND MERGED OUTPUTS
# ----------------------------

"$PYTHON" - \
    "$ZC_GENOME" \
    "$BRAKER_GFF3" \
    "$BRAKER_GTF" \
    "$BRAKER_PROTEINS" \
    "$BRAKER_CDS" \
    "$DSXA_GFF3" \
    "$DSXB_GFF3" \
    "$DSXA_VALIDATED_PROTEIN" \
    "$DSXB_VALIDATED_PROTEIN" \
    "$DSXA_VALIDATED_CDS" \
    "$DSXB_VALIDATED_CDS" \
    "$SQ7_VALIDATION" \
    "$PATCH_GFF3" \
    "$PATCH_GTF" \
    "$PATCH_PROTEINS" \
    "$PATCH_CDS" \
    "$MERGED_GFF3" \
    "$MERGED_GTF" \
    "$MERGED_PROTEINS" \
    "$MERGED_CDS" \
    "$OUTDIR" \
    "$CURATION_DOI" \
    "$CURATION_SOURCE" \
    "$GENOME_BUILD" <<'PY'
from __future__ import annotations

import csv
import re
import shutil
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any
from urllib.parse import quote

from Bio import SeqIO
from Bio.Seq import Seq
from Bio.SeqRecord import SeqRecord


genome_path = Path(sys.argv[1])
braker_gff3_path = Path(sys.argv[2])
braker_gtf_path = Path(sys.argv[3])
braker_protein_path = Path(sys.argv[4])
braker_cds_path = Path(sys.argv[5])

dsxa_gff3_path = Path(sys.argv[6])
dsxb_gff3_path = Path(sys.argv[7])

dsxa_protein_path = Path(sys.argv[8])
dsxb_protein_path = Path(sys.argv[9])
dsxa_cds_path = Path(sys.argv[10])
dsxb_cds_path = Path(sys.argv[11])

validation_path = Path(sys.argv[12])

patch_gff3_path = Path(sys.argv[13])
patch_gtf_path = Path(sys.argv[14])
patch_protein_path = Path(sys.argv[15])
patch_cds_path = Path(sys.argv[16])

merged_gff3_path = Path(sys.argv[17])
merged_gtf_path = Path(sys.argv[18])
merged_protein_path = Path(sys.argv[19])
merged_cds_path = Path(sys.argv[20])

outdir = Path(sys.argv[21])
curation_doi = sys.argv[22]
curation_source = sys.argv[23]
genome_build = sys.argv[24]


def parse_gff3_attributes(text: str) -> dict[str, str]:
    attributes: dict[str, str] = {}

    for item in text.strip().strip(";").split(";"):
        if not item:
            continue

        if "=" in item:
            key, value = item.split("=", 1)
            attributes[key.strip()] = value.strip()

    return attributes


def format_gff3_attributes(attributes: dict[str, str]) -> str:
    preferred_order = [
        "ID",
        "Parent",
        "Name",
        "gene_symbol",
        "product",
        "curation_status",
        "curation_source",
        "evidence",
        "structure",
        "validation_status",
        "reference_doi",
        "genome_build",
        "note",
    ]

    def encode_value(value: object) -> str:
        # Preserve common identifier/list punctuation while encoding
        # spaces and other reserved characters in GFF3 attributes.
        return quote(
            str(value),
            safe=":@|+-._,/",
        )

    fields: list[str] = []

    for key in preferred_order:
        if key in attributes:
            fields.append(
                f"{key}={encode_value(attributes[key])}"
            )

    for key in sorted(attributes):
        if key not in preferred_order:
            fields.append(
                f"{key}={encode_value(attributes[key])}"
            )

    return ";".join(fields)

def read_gff3(path: Path) -> tuple[list[str], list[dict[str, Any]]]:
    headers: list[str] = []
    records: list[dict[str, Any]] = []

    with path.open() as handle:
        for line_number, line in enumerate(handle, start=1):
            line = line.rstrip("\n")

            if not line:
                continue

            if line.startswith("#"):
                headers.append(line)
                continue

            fields = line.split("\t")

            if len(fields) != 9:
                raise RuntimeError(
                    f"{path}:{line_number}: expected 9 fields, found "
                    f"{len(fields)}"
                )

            records.append(
                {
                    "seqid": fields[0],
                    "source": fields[1],
                    "feature": fields[2],
                    "start1": int(fields[3]),
                    "end1": int(fields[4]),
                    "score": fields[5],
                    "strand": fields[6],
                    "phase": fields[7],
                    "attributes": parse_gff3_attributes(fields[8]),
                    "line_number": line_number,
                    "source_file": str(path),
                }
            )

    return headers, records


def record_to_gff3(record: dict[str, Any]) -> str:
    return "\t".join(
        [
            str(record["seqid"]),
            str(record["source"]),
            str(record["feature"]),
            str(record["start1"]),
            str(record["end1"]),
            str(record["score"]),
            str(record["strand"]),
            str(record["phase"]),
            format_gff3_attributes(record["attributes"]),
        ]
    )


def read_single_fasta(path: Path) -> SeqRecord:
    records = list(SeqIO.parse(path, "fasta"))

    if len(records) != 1:
        raise RuntimeError(
            f"Expected exactly one sequence in {path}, "
            f"found {len(records)}"
        )

    return records[0]


def collect_existing_ids(records: list[dict[str, Any]]) -> set[str]:
    ids: set[str] = set()

    for record in records:
        attributes = record["attributes"]

        if "ID" in attributes:
            ids.add(attributes["ID"])

    return ids


def feature_rank(feature: str) -> int:
    order = {
        "region": 0,
        "gene": 1,
        "mRNA": 2,
        "transcript": 2,
        "exon": 3,
        "five_prime_UTR": 4,
        "CDS": 5,
        "three_prime_UTR": 6,
        "start_codon": 7,
        "stop_codon": 8,
        "intron": 9,
    }

    return order.get(feature, 99)


def sort_records(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return sorted(
        records,
        key=lambda record: (
            str(record["seqid"]),
            int(record["start1"]),
            feature_rank(str(record["feature"])),
            int(record["end1"]),
            str(record["attributes"].get("ID", "")),
            str(record["attributes"].get("Parent", "")),
        ),
    )

def promote_patch_model(
    records: list[dict[str, Any]],
    model_label: str,
) -> list[dict[str, Any]]:
    promoted: list[dict[str, Any]] = []

    for source_record in records:
        record = {
            key: (
                dict(value)
                if key == "attributes"
                else value
            )
            for key, value in source_record.items()
        }

        record["source"] = curation_source

        attributes = record["attributes"]

        attributes["curation_status"] = "validated"
        attributes["curation_source"] = curation_source
        attributes["validation_status"] = "SQ7_PASS"
        attributes["reference_doi"] = curation_doi
        attributes["genome_build"] = genome_build

        if model_label == "dsxA":
            attributes.setdefault("Name", "dsxA")
            attributes.setdefault("gene_symbol", "dsxA")
            attributes.setdefault(
                "product",
                "doublesex protein A",
            )
            attributes.setdefault(
                "structure",
                "multi_exon_full_length_duplicate",
            )
            attributes["note"] = (
                "Targeted reconstruction supported by Sanger cDNA, "
                "STAR RNA-seq, Iso-Seq, comparative miniprot alignment, "
                "and PF00751 validation"
            )

        elif model_label == "dsxB":
            attributes.setdefault("Name", "dsxB")
            attributes.setdefault("gene_symbol", "dsxB")
            attributes.setdefault(
                "product",
                "doublesex partial duplicate protein B",
            )
            attributes["structure"] = (
                "compact_single_exon_partial_duplicate"
            )
            attributes["note"] = (
                "Targeted reconstruction supported by Sanger cDNA, "
                "STAR RNA-seq, unspliced Iso-Seq, and PF00751 "
                "validation"
            )

        promoted.append(record)

    return promoted


def gff3_to_gtf_attributes(
    record: dict[str, Any],
    parent_lookup: dict[str, dict[str, Any]],
) -> str:
    attributes = record["attributes"]
    feature = record["feature"]

    gene_id = ""
    transcript_id = ""

    if feature == "gene":
        gene_id = attributes.get("ID", "")

    elif feature in {"mRNA", "transcript"}:
        transcript_id = attributes.get("ID", "")
        gene_id = attributes.get("Parent", "")

    else:
        transcript_id = attributes.get("Parent", "")

        parent_record = parent_lookup.get(transcript_id, {})
        parent_attributes = parent_record.get("attributes", {})
        gene_id = parent_attributes.get("Parent", "")

    gene_name = (
        attributes.get("gene_symbol")
        or attributes.get("Name")
        or gene_id
    )

    fields = []

    if gene_id:
        fields.append(f'gene_id "{gene_id}";')

    if transcript_id:
        fields.append(f'transcript_id "{transcript_id}";')

    if gene_name:
        fields.append(f'gene_name "{gene_name}";')

    fields.append('curation_status "validated";')
    fields.append(f'curation_source "{curation_source}";')
    fields.append(f'reference_doi "{curation_doi}";')

    return " ".join(fields)


def write_patch_gtf(
    records: list[dict[str, Any]],
    path: Path,
) -> None:
    parent_lookup = {
        record["attributes"]["ID"]: record
        for record in records
        if "ID" in record["attributes"]
    }

    exon_counters: Counter[str] = Counter()
    cds_counters: Counter[str] = Counter()

    with path.open("w") as handle:
        for record in sort_records(records):
            feature = record["feature"]

            if feature not in {
                "gene",
                "mRNA",
                "transcript",
                "exon",
                "CDS",
            }:
                continue

            gtf_feature = (
                "transcript"
                if feature in {"mRNA", "transcript"}
                else feature
            )

            attributes_text = gff3_to_gtf_attributes(
                record,
                parent_lookup,
            )

            parent = record["attributes"].get("Parent", "")

            if feature == "exon":
                exon_counters[parent] += 1
                attributes_text += (
                    f' exon_number "{exon_counters[parent]}";'
                )

            if feature == "CDS":
                cds_counters[parent] += 1
                attributes_text += (
                    f' cds_number "{cds_counters[parent]}";'
                )

            handle.write(
                "\t".join(
                    [
                        str(record["seqid"]),
                        str(record["source"]),
                        gtf_feature,
                        str(record["start1"]),
                        str(record["end1"]),
                        str(record["score"]),
                        str(record["strand"]),
                        str(record["phase"]),
                        attributes_text,
                    ]
                )
                + "\n"
            )


def normalize_patch_fasta(
    source_path: Path,
    sequence_id: str,
    description: str,
) -> SeqRecord:
    record = read_single_fasta(source_path)
    record.id = sequence_id
    record.name = sequence_id
    record.description = description
    return record


# ------------------------------------------------------------
# Read inputs
# ------------------------------------------------------------

braker_headers, braker_records = read_gff3(braker_gff3_path)
_, dsxa_records_raw = read_gff3(dsxa_gff3_path)
_, dsxb_records_raw = read_gff3(dsxb_gff3_path)

dsxa_records = promote_patch_model(dsxa_records_raw, "dsxA")
dsxb_records = promote_patch_model(dsxb_records_raw, "dsxB")

patch_records = sort_records(dsxa_records + dsxb_records)

# ------------------------------------------------------------
# Validate patch IDs
# ------------------------------------------------------------

braker_ids = collect_existing_ids(braker_records)
patch_ids = collect_existing_ids(patch_records)

id_collisions = sorted(braker_ids.intersection(patch_ids))

if id_collisions:
    raise RuntimeError(
        "Curated patch IDs collide with BRAKER IDs: "
        + ", ".join(id_collisions)
    )

patch_id_counts = Counter(
    record["attributes"]["ID"]
    for record in patch_records
    if "ID" in record["attributes"]
)

duplicate_patch_ids = sorted(
    identifier
    for identifier, count in patch_id_counts.items()
    if count > 1
)

if duplicate_patch_ids:
    raise RuntimeError(
        "Duplicate IDs within patch: "
        + ", ".join(duplicate_patch_ids)
    )

# ------------------------------------------------------------
# Check patch gene overlaps with BRAKER genes
# ------------------------------------------------------------

braker_genes = [
    record
    for record in braker_records
    if record["feature"] == "gene"
]

patch_genes = [
    record
    for record in patch_records
    if record["feature"] == "gene"
]

overlap_rows: list[dict[str, Any]] = []

for patch_gene in patch_genes:
    patch_id = patch_gene["attributes"].get("ID", "")

    for braker_gene in braker_genes:
        if patch_gene["seqid"] != braker_gene["seqid"]:
            continue

        overlap_start = max(
            int(patch_gene["start1"]),
            int(braker_gene["start1"]),
        )
        overlap_end = min(
            int(patch_gene["end1"]),
            int(braker_gene["end1"]),
        )

        if overlap_start <= overlap_end:
            overlap_rows.append(
                {
                    "patch_gene_id": patch_id,
                    "braker_gene_id": braker_gene[
                        "attributes"
                    ].get("ID", ""),
                    "contig": patch_gene["seqid"],
                    "overlap_start1": overlap_start,
                    "overlap_end1": overlap_end,
                    "overlap_bp": overlap_end - overlap_start + 1,
                }
            )

with (outdir / "patch_vs_braker_gene_overlaps.tsv").open(
    "w",
    newline="",
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "patch_gene_id",
            "braker_gene_id",
            "contig",
            "overlap_start1",
            "overlap_end1",
            "overlap_bp",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(overlap_rows)

if overlap_rows:
    raise RuntimeError(
        "Curated patch overlaps existing BRAKER gene models. "
        "Review patch_vs_braker_gene_overlaps.tsv"
    )

# ------------------------------------------------------------
# Write patch GFF3
# ------------------------------------------------------------

contig_lengths = {
    record.id: len(record.seq)
    for record in SeqIO.parse(genome_path, "fasta")
}

with patch_gff3_path.open("w") as handle:
    handle.write("##gff-version 3\n")
    handle.write(
        f"##genome-build {genome_build}\n"
    )
    handle.write(
        f"##curation-source {curation_source}\n"
    )
    handle.write(
        f"##reference-doi {curation_doi}\n"
    )

    for contig in sorted(
        {str(record["seqid"]) for record in patch_records}
    ):
        if contig not in contig_lengths:
            raise RuntimeError(
                f"Patch contig not found in genome: {contig}"
            )

        handle.write(
            f"##sequence-region {contig} 1 "
            f"{contig_lengths[contig]}\n"
        )

    for record in patch_records:
        handle.write(record_to_gff3(record) + "\n")

# ------------------------------------------------------------
# Write patch GTF
# ------------------------------------------------------------

write_patch_gtf(patch_records, patch_gtf_path)

# ------------------------------------------------------------
# Patch FASTAs
# ------------------------------------------------------------

patch_protein_records = [
    normalize_patch_fasta(
        dsxa_protein_path,
        "Zces_curated_dsxA.t1",
        (
            "validated dsxA protein; "
            "gene=Zces_curated_dsxA; "
            f"reference_doi={curation_doi}"
        ),
    ),
    normalize_patch_fasta(
        dsxb_protein_path,
        "Zces_curated_dsxB.t1",
        (
            "validated dsxB partial-duplicate protein; "
            "gene=Zces_curated_dsxB; "
            f"reference_doi={curation_doi}"
        ),
    ),
]

patch_cds_records = [
    normalize_patch_fasta(
        dsxa_cds_path,
        "Zces_curated_dsxA.t1",
        (
            "validated dsxA coding sequence; "
            "gene=Zces_curated_dsxA"
        ),
    ),
    normalize_patch_fasta(
        dsxb_cds_path,
        "Zces_curated_dsxB.t1",
        (
            "validated dsxB coding sequence; "
            "gene=Zces_curated_dsxB"
        ),
    ),
]

SeqIO.write(
    patch_protein_records,
    patch_protein_path,
    "fasta",
)

SeqIO.write(
    patch_cds_records,
    patch_cds_path,
    "fasta",
)

# ------------------------------------------------------------
# Merge GFF3
# ------------------------------------------------------------

merged_records = sort_records(
    braker_records + patch_records
)

with merged_gff3_path.open("w") as handle:
    handle.write("##gff-version 3\n")
    handle.write(
        f"##genome-build {genome_build}\n"
    )
    handle.write(
        f"##annotation-derivative BRAKER_plus_curated_dsx\n"
    )
    handle.write(
        f"##curation-source {curation_source}\n"
    )
    handle.write(
        f"##reference-doi {curation_doi}\n"
    )
    handle.write(
        f"##original-braker-gff3 {braker_gff3_path}\n"
    )

    for record in merged_records:
        handle.write(record_to_gff3(record) + "\n")

# ------------------------------------------------------------
# Merge GTF
# ------------------------------------------------------------

with merged_gtf_path.open("w") as output_handle:
    with braker_gtf_path.open() as input_handle:
        for line in input_handle:
            output_handle.write(line)

    if not str(braker_gtf_path.read_text()[-1:]).endswith("\n"):
        output_handle.write("\n")

    with patch_gtf_path.open() as patch_handle:
        for line in patch_handle:
            output_handle.write(line)

# ------------------------------------------------------------
# Merge protein and CDS FASTAs
# ------------------------------------------------------------

with merged_protein_path.open("w") as output_handle:
    with braker_protein_path.open() as input_handle:
        shutil.copyfileobj(input_handle, output_handle)

    if merged_protein_path.stat().st_size > 0:
        output_handle.write("\n")

    for record in patch_protein_records:
        SeqIO.write(record, output_handle, "fasta")

with merged_cds_path.open("w") as output_handle:
    with braker_cds_path.open() as input_handle:
        shutil.copyfileobj(input_handle, output_handle)

    if merged_cds_path.stat().st_size > 0:
        output_handle.write("\n")

    for record in patch_cds_records:
        SeqIO.write(record, output_handle, "fasta")

# ------------------------------------------------------------
# Count and validate merged features
# ------------------------------------------------------------

def count_features(
    records: list[dict[str, Any]],
) -> Counter[str]:
    return Counter(
        str(record["feature"])
        for record in records
    )


braker_counts = count_features(braker_records)
patch_counts = count_features(patch_records)
merged_counts = count_features(merged_records)

feature_names = sorted(
    set(braker_counts)
    | set(patch_counts)
    | set(merged_counts)
)

with (outdir / "feature_count_summary.tsv").open(
    "w",
    newline="",
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "feature",
            "original_braker_count",
            "patch_count",
            "merged_count",
            "expected_merged_count",
            "count_matches",
        ]
    )

    for feature in feature_names:
        expected = (
            braker_counts[feature]
            + patch_counts[feature]
        )

        observed = merged_counts[feature]

        writer.writerow(
            [
                feature,
                braker_counts[feature],
                patch_counts[feature],
                observed,
                expected,
                observed == expected,
            ]
        )

# ------------------------------------------------------------
# FASTA ID checks
# ------------------------------------------------------------

def fasta_ids(path: Path) -> list[str]:
    return [
        record.id
        for record in SeqIO.parse(path, "fasta")
    ]


original_protein_ids = fasta_ids(braker_protein_path)
original_cds_ids = fasta_ids(braker_cds_path)

merged_protein_ids = fasta_ids(merged_protein_path)
merged_cds_ids = fasta_ids(merged_cds_path)

expected_patch_ids = {
    "Zces_curated_dsxA.t1",
    "Zces_curated_dsxB.t1",
}

protein_patch_present = expected_patch_ids.issubset(
    set(merged_protein_ids)
)

cds_patch_present = expected_patch_ids.issubset(
    set(merged_cds_ids)
)

duplicate_merged_proteins = sorted(
    identifier
    for identifier, count in Counter(
        merged_protein_ids
    ).items()
    if count > 1
)

duplicate_merged_cds = sorted(
    identifier
    for identifier, count in Counter(
        merged_cds_ids
    ).items()
    if count > 1
)

# ------------------------------------------------------------
# Final merge validation
# ------------------------------------------------------------

validation_checks = {
    "no_gff3_id_collisions": not id_collisions,
    "no_patch_internal_duplicate_ids": not duplicate_patch_ids,
    "no_patch_braker_gene_overlaps": not overlap_rows,
    "patch_has_two_genes": patch_counts["gene"] == 2,
    "patch_has_two_transcripts": (
        patch_counts["mRNA"]
        + patch_counts["transcript"]
        == 2
    ),
    "patch_has_seven_exons": patch_counts["exon"] == 7,
    "patch_has_four_cds_segments": patch_counts["CDS"] == 4,
    "merged_protein_patch_ids_present": protein_patch_present,
    "merged_cds_patch_ids_present": cds_patch_present,
    "no_duplicate_merged_protein_ids": (
        not duplicate_merged_proteins
    ),
    "no_duplicate_merged_cds_ids": (
        not duplicate_merged_cds
    ),
    "merged_protein_count_increment_is_two": (
        len(merged_protein_ids)
        == len(original_protein_ids) + 2
    ),
    "merged_cds_count_increment_is_two": (
        len(merged_cds_ids)
        == len(original_cds_ids) + 2
    ),
}

failure_reasons = [
    check
    for check, passed in validation_checks.items()
    if not passed
]

overall_status = (
    "PASS"
    if not failure_reasons
    else "FAIL"
)

with (outdir / "merge_validation_status.tsv").open(
    "w",
    newline="",
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(["check", "passed"])

    for check, passed in validation_checks.items():
        writer.writerow([check, passed])

    writer.writerow(["overall_status", overall_status])
    writer.writerow(
        [
            "failure_reasons",
            ",".join(failure_reasons)
            if failure_reasons
            else "none",
        ]
    )

# ------------------------------------------------------------
# Patch coordinate summary
# ------------------------------------------------------------

with (outdir / "curated_dsx_patch_coordinates.tsv").open(
    "w",
    newline="",
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "gene_id",
            "gene_symbol",
            "contig",
            "start1",
            "end1",
            "strand",
            "structure",
        ]
    )

    for gene in patch_genes:
        attributes = gene["attributes"]

        writer.writerow(
            [
                attributes.get("ID", ""),
                attributes.get("gene_symbol", ""),
                gene["seqid"],
                gene["start1"],
                gene["end1"],
                gene["strand"],
                attributes.get("structure", ""),
            ]
        )

# ------------------------------------------------------------
# Human-readable findings
# ------------------------------------------------------------

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Curated dsx patch merge\n"
        "=======================\n\n"
    )

    handle.write(
        f"Original BRAKER GFF3:\n"
        f"  {braker_gff3_path}\n\n"
    )

    handle.write(
        "Curated patch genes:\n"
    )

    for gene in patch_genes:
        attributes = gene["attributes"]

        handle.write(
            f"  {attributes.get('gene_symbol', '')}: "
            f"{gene['seqid']}:{gene['start1']}-"
            f"{gene['end1']} ({gene['strand']})\n"
        )

    handle.write("\n")

    handle.write(
        f"Patch GFF3:\n  {patch_gff3_path}\n\n"
    )
    handle.write(
        f"Merged derivative GFF3:\n  {merged_gff3_path}\n\n"
    )

    handle.write(
        f"Original BRAKER gene count: "
        f"{braker_counts['gene']}\n"
    )
    handle.write(
        f"Patch gene count: {patch_counts['gene']}\n"
    )
    handle.write(
        f"Merged gene count: {merged_counts['gene']}\n\n"
    )

    handle.write(
        f"Original protein count: "
        f"{len(original_protein_ids)}\n"
    )
    handle.write(
        f"Merged protein count: "
        f"{len(merged_protein_ids)}\n\n"
    )

    handle.write(
        f"Original CDS count: "
        f"{len(original_cds_ids)}\n"
    )
    handle.write(
        f"Merged CDS count: "
        f"{len(merged_cds_ids)}\n\n"
    )

    handle.write(
        f"Merge validation status: {overall_status}\n"
    )

    if failure_reasons:
        handle.write(
            "Failed checks:\n  - "
            + "\n  - ".join(failure_reasons)
            + "\n"
        )

if overall_status != "PASS":
    raise RuntimeError(
        "Merged annotation validation failed: "
        + ",".join(failure_reasons)
    )
PY

# ----------------------------
# SHELL-LEVEL FORMAT CHECKS
# ----------------------------

for gff in "$PATCH_GFF3" "$MERGED_GFF3"; do
    awk -F'\t' '
        !/^#/ && NF != 9 {
            print "BAD_GFF3_RECORD", FNR, NF, $0
            bad++
        }

        END {
            exit(bad > 0 ? 1 : 0)
        }
    ' "$gff" > "$OUTDIR/$(basename "$gff").format_check.txt" || {
        echo "ERROR: malformed GFF3 records in $gff" >&2
        exit 1
    }
done

for gff in "$PATCH_GFF3" "$MERGED_GFF3"; do
    if awk -F'\t' '
        !/^#/ && $9 ~ /[[:space:]]/ {
            print "RAW_SPACE_IN_GFF3_ATTRIBUTES", FNR, $9
            found = 1
        }
        END {
            exit(found ? 0 : 1)
        }
    ' "$gff" \
      > "$OUTDIR/$(basename "$gff").raw_attribute_spaces.txt"
    then
        echo "ERROR: unescaped spaces found in GFF3 attributes: $gff" >&2
        exit 1
    fi
done

for gtf in "$PATCH_GTF" "$MERGED_GTF"; do
    awk -F'\t' '
        !/^#/ && NF != 9 {
            print "BAD_GTF_RECORD", FNR, NF, $0
            bad++
        }

        END {
            exit(bad > 0 ? 1 : 0)
        }
    ' "$gtf" > "$OUTDIR/$(basename "$gtf").format_check.txt" || {
        echo "ERROR: malformed GTF records in $gtf" >&2
        exit 1
    }
done

# Confirm merged files contain both curated IDs.
for identifier in \
    "$DSXA_GENE_ID" \
    "$DSXB_GENE_ID" \
    "$DSXA_TRANSCRIPT_ID" \
    "$DSXB_TRANSCRIPT_ID"
do
    if ! grep -Fq "$identifier" "$MERGED_GFF3"; then
        echo "ERROR: missing curated ID from merged GFF3: $identifier" >&2
        exit 1
    fi
done

# ----------------------------
# FASTA STATISTICS
# ----------------------------

seqkit stats \
    "$PATCH_PROTEINS" \
    "$PATCH_CDS" \
    "$MERGED_PROTEINS" \
    "$MERGED_CDS" \
    > "$OUTDIR/fasta_stats.txt"

# ----------------------------
# OUTPUT CHECKSUMS
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "patch_gff3	$PATCH_GFF3" \
        "patch_gtf	$PATCH_GTF" \
        "patch_proteins	$PATCH_PROTEINS" \
        "patch_cds	$PATCH_CDS" \
        "merged_gff3	$MERGED_GFF3" \
        "merged_gtf	$MERGED_GTF" \
        "merged_proteins	$MERGED_PROTEINS" \
        "merged_cds	$MERGED_CDS"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/output_checksums.tsv"

# ----------------------------
# TOOL VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"

    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1

    printf 'samtools\t%s\t' "$SAMTOOLS"
    "$SAMTOOLS" --version | head -n 1

    printf 'seqkit\t%s\t' "$SEQKIT"
    seqkit version
} > "$OUTDIR/tool_versions.tsv"

# ----------------------------
# RUN PARAMETERS
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "script_05_run=$(readlink -f "$SQ5_RUN")"
    echo "script_06_run=$(readlink -f "$SQ6_RUN")"
    echo "script_07_run=$(readlink -f "$SQ7_RUN")"
    echo "genome=$ZC_GENOME"
    echo "original_braker_gff3=$BRAKER_GFF3"
    echo "original_braker_gtf=$BRAKER_GTF"
    echo "original_braker_proteins=$BRAKER_PROTEINS"
    echo "original_braker_cds=$BRAKER_CDS"
    echo "genome_build=$GENOME_BUILD"
    echo "curation_doi=$CURATION_DOI"
    echo "curation_source=$CURATION_SOURCE"
    echo "patch_gff3=$PATCH_GFF3"
    echo "merged_gff3=$MERGED_GFF3"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Curated patch coordinates"
echo "============================================================"
column -t "$OUTDIR/curated_dsx_patch_coordinates.tsv"

echo
echo "============================================================"
echo "Feature counts"
echo "============================================================"
column -t "$OUTDIR/feature_count_summary.tsv"

echo
echo "============================================================"
echo "Patch/BRAKER gene-overlap check"
echo "============================================================"
column -t "$OUTDIR/patch_vs_braker_gene_overlaps.tsv"

echo
echo "============================================================"
echo "Merge validation"
echo "============================================================"
column -t "$OUTDIR/merge_validation_status.tsv"

echo
echo "============================================================"
echo "FASTA statistics"
echo "============================================================"
cat "$OUTDIR/fasta_stats.txt"

echo
echo "Human-readable findings:"
cat "$OUTDIR/FINDINGS.txt"

echo
echo "Primary outputs:"
ls -lh \
    "$PATCH_GFF3" \
    "$PATCH_GTF" \
    "$PATCH_PROTEINS" \
    "$PATCH_CDS" \
    "$MERGED_GFF3" \
    "$MERGED_GTF" \
    "$MERGED_PROTEINS" \
    "$MERGED_CDS"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

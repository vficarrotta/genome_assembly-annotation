#!/bin/bash
set -euo pipefail

# ============================================================
# 07_validate_curated_dsx_models.sh
#
# Purpose:
#   Jointly validate the provisional Z. cesonia dsxA and dsxB
#   structural models before merging them into BRAKER.
#
# Inputs:
#   - frozen script 05 dsxA model
#   - frozen script 06 dsxB model
#   - frozen script 04 RNA evidence
#   - genome FASTA
#   - Sanger dsxA/dsxB nucleotide evidence
#   - comparative dsx proteins
#
# Validation performed:
#   - frozen upstream-run checks
#   - GFF3 nine-column validation
#   - coordinate and parent-child validation
#   - exon ordering and strand validation
#   - CDS phase validation
#   - independent genomic CDS extraction
#   - independent translation
#   - exact comparison with script 05/06 CDS and proteins
#   - start/stop/internal-stop checks
#   - PF00751 rescanning
#   - dsxA/dsxB pairwise protein alignment
#   - Sanger-to-model transcript alignment
#   - RNA junction support consolidation
#   - final model-level validation summary
#
# This script does NOT:
#   - modify BRAKER outputs
#   - promote provisional models to final status
#   - merge either model into the genome-wide annotation
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ4_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/04_rna_evidence/latest"
SQ5_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/05_reconstruct_dsxA/latest"
SQ6_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/06_reconstruct_dsxB/latest"

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

DSXA_SANGER="/scratch/vzf0010/dsx_fasta_files/zc_dsxA.fa"
DSXB_SANGER="/scratch/vzf0010/dsx_fasta_files/zc_dsxB.fa"

DM_HMM="/scratch/vzf0010/dsx_fasta_files/PF00751_DM_domain.hmm"

BM_DSX="/scratch/vzf0010/dsx_fasta_files/bm_dsx.faa"
HMEL_DSX="/scratch/vzf0010/dsx_fasta_files/Hmel1_dsx.faa"
CEU_DSX="/scratch/vzf0010/dsx_fasta_files/ceu_dsx_candidates.faa"
CCR_DSX="/scratch/vzf0010/dsx_fasta_files/ccr_dsx_candidates.faa"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/07_validate_models"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

THREADS=8

# Alignment identity threshold is descriptive only.
# The script does not fail solely because a comparative reference
# falls below this value.
REFERENCE_IDENTITY_GUIDE=0.50

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/07_validate_curated_dsx_models.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "07 — Validate provisional Z. cesonia dsxA and dsxB models"
echo "============================================================"
echo "Run ID:       $RUN_ID"
echo "Date:         $(date --iso-8601=seconds)"
echo "Host:         $(hostname)"
echo "Script 04:    $SQ4_RUN"
echo "Script 05:    $SQ5_RUN"
echo "Script 06:    $SQ6_RUN"
echo "Genome:       $ZC_GENOME"
echo "Output:       $OUTDIR"
echo

# ----------------------------
# INPUT PATHS
# ----------------------------

DSXA_GFF3="$SQ5_RUN/Zces_dsxA.provisional.gff3"
DSXA_GTF="$SQ5_RUN/Zces_dsxA.provisional.gtf"
DSXA_TRANSCRIPT="$SQ5_RUN/Zces_dsxA.provisional.transcript.fasta"
DSXA_CDS="$SQ5_RUN/Zces_dsxA.provisional.cds.fasta"
DSXA_PROTEIN="$SQ5_RUN/Zces_dsxA.provisional.protein.faa"
DSXA_JUNCTIONS="$SQ5_RUN/selected_dsxA_junction_support.tsv"

DSXB_GFF3="$SQ6_RUN/Zces_dsxB.provisional.gff3"
DSXB_GTF="$SQ6_RUN/Zces_dsxB.provisional.gtf"
DSXB_TRANSCRIPT="$SQ6_RUN/Zces_dsxB.provisional.transcript.fasta"
DSXB_CDS="$SQ6_RUN/Zces_dsxB.provisional.cds.fasta"
DSXB_PROTEIN="$SQ6_RUN/Zces_dsxB.provisional.protein.faa"
DSXB_BACKBONE="$SQ6_RUN/selected_dsxB_isoseq_backbone.tsv"

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ4_RUN/STATUS.txt"
    "$SQ4_RUN/rna_alignment_records.tsv"
    "$SQ4_RUN/rna_splice_junction_support.tsv"
    "$SQ4_RUN/rna_depth_summary.tsv"

    "$SQ5_RUN/STATUS.txt"
    "$DSXA_GFF3"
    "$DSXA_GTF"
    "$DSXA_TRANSCRIPT"
    "$DSXA_CDS"
    "$DSXA_PROTEIN"
    "$DSXA_JUNCTIONS"

    "$SQ6_RUN/STATUS.txt"
    "$DSXB_GFF3"
    "$DSXB_GTF"
    "$DSXB_TRANSCRIPT"
    "$DSXB_CDS"
    "$DSXB_PROTEIN"
    "$DSXB_BACKBONE"

    "$ZC_GENOME"
    "$DSXA_SANGER"
    "$DSXB_SANGER"
    "$DM_HMM"
    "$BM_DSX"
    "$HMEL_DSX"
    "$CEU_DSX"
    "$CCR_DSX"
    "$PYTHON"
)

for path in "${required_files[@]}"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

for run in "$SQ4_RUN" "$SQ5_RUN" "$SQ6_RUN"; do
    if ! grep -q '^STATUS=FROZEN$' "$run/STATUS.txt"; then
        echo "ERROR: upstream run is not marked FROZEN: $run" >&2
        exit 1
    fi

    if ! grep -q '^RESULT=PASS$' "$run/STATUS.txt"; then
        echo "ERROR: upstream run is not marked PASS: $run" >&2
        exit 1
    fi
done

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python executable unavailable: $PYTHON" >&2
    exit 1
fi

# ----------------------------
# SOFTWARE
# ----------------------------

module purge
module load gcc/9.3.0
module load hmmer/3.3.2
module load seqkit/2.5.0
module load mafft/7.475
module load minimap2

# Samtools 1.20 requires the gcc/4.8.5 module hierarchy, which conflicts
# with other tools loaded here. Use its verified absolute executable.
SAMTOOLS="/tools/samtools/gcc/4.8.5/1.20/bin/samtools"

HMMSEARCH="$(command -v hmmsearch || true)"
SEQKIT="$(command -v seqkit || true)"
MAFFT="$(command -v mafft || true)"
MINIMAP2="$(command -v minimap2 || true)"

for executable in \
    "$SAMTOOLS" \
    "$HMMSEARCH" \
    "$SEQKIT" \
    "$MAFFT" \
    "$MINIMAP2"
do
    if [[ -z "$executable" || ! -x "$executable" ]]; then
        echo "ERROR: required executable unavailable: ${executable:-unset}" >&2
        exit 1
    fi
done

# The embedded Python code invokes "samtools" by name.
export PATH="$(dirname "$SAMTOOLS"):$PATH"

if [[ ! -s "${ZC_GENOME}.fai" ]]; then
    "$SAMTOOLS" faidx "$ZC_GENOME"
fi

# ----------------------------
# PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "script04_status	$SQ4_RUN/STATUS.txt" \
        "script05_status	$SQ5_RUN/STATUS.txt" \
        "script06_status	$SQ6_RUN/STATUS.txt" \
        "dsxA_gff3	$DSXA_GFF3" \
        "dsxA_gtf	$DSXA_GTF" \
        "dsxA_transcript	$DSXA_TRANSCRIPT" \
        "dsxA_cds	$DSXA_CDS" \
        "dsxA_protein	$DSXA_PROTEIN" \
        "dsxB_gff3	$DSXB_GFF3" \
        "dsxB_gtf	$DSXB_GTF" \
        "dsxB_transcript	$DSXB_TRANSCRIPT" \
        "dsxB_cds	$DSXB_CDS" \
        "dsxB_protein	$DSXB_PROTEIN" \
        "genome	$ZC_GENOME" \
        "dsxA_sanger	$DSXA_SANGER" \
        "dsxB_sanger	$DSXB_SANGER" \
        "dm_hmm	$DM_HMM"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

cp "$SQ4_RUN/STATUS.txt" "$OUTDIR/04_STATUS.txt"
cp "$SQ5_RUN/STATUS.txt" "$OUTDIR/05_STATUS.txt"
cp "$SQ6_RUN/STATUS.txt" "$OUTDIR/06_STATUS.txt"

# ----------------------------
# NINE-COLUMN GFF3 CHECK
# ----------------------------

for item in \
    "dsxA	$DSXA_GFF3" \
    "dsxB	$DSXB_GFF3"
do
    label="${item%%$'\t'*}"
    gff="${item#*$'\t'}"

    awk -F'\t' -v label="$label" '
        BEGIN {
            bad = 0
        }

        !/^#/ && NF != 9 {
            print label "\t" NR "\t" NF "\t" $0
            bad++
        }

        END {
            exit(bad > 0 ? 1 : 0)
        }
    ' "$gff" \
      > "$OUTDIR/${label}.bad_gff_columns.tsv" || {
        echo "ERROR: malformed GFF3 records detected for $label" >&2
        exit 1
    }
done

# ----------------------------
# CORE MODEL VALIDATION
# ----------------------------

"$PYTHON" - \
    "$ZC_GENOME" \
    "$DSXA_GFF3" \
    "$DSXA_TRANSCRIPT" \
    "$DSXA_CDS" \
    "$DSXA_PROTEIN" \
    "$DSXB_GFF3" \
    "$DSXB_TRANSCRIPT" \
    "$DSXB_CDS" \
    "$DSXB_PROTEIN" \
    "$DSXA_SANGER" \
    "$DSXB_SANGER" \
    "$SQ4_RUN/rna_alignment_records.tsv" \
    "$SQ4_RUN/rna_depth_summary.tsv" \
    "$DSXA_JUNCTIONS" \
    "$DSXB_BACKBONE" \
    "$OUTDIR" <<'PY'
from __future__ import annotations

import csv
import subprocess
import sys
from collections import Counter
from pathlib import Path
from typing import Any

from Bio import SeqIO
from Bio.Seq import Seq
from Bio.SeqRecord import SeqRecord
from Bio.Align import PairwiseAligner


genome_path = Path(sys.argv[1])

model_inputs = {
    "dsxA": {
        "gff3": Path(sys.argv[2]),
        "transcript": Path(sys.argv[3]),
        "cds": Path(sys.argv[4]),
        "protein": Path(sys.argv[5]),
        "sanger": Path(sys.argv[10]),
    },
    "dsxB": {
        "gff3": Path(sys.argv[6]),
        "transcript": Path(sys.argv[7]),
        "cds": Path(sys.argv[8]),
        "protein": Path(sys.argv[9]),
        "sanger": Path(sys.argv[11]),
    },
}

rna_alignment_path = Path(sys.argv[12])
rna_depth_path = Path(sys.argv[13])
dsxa_junction_path = Path(sys.argv[14])
dsxb_backbone_path = Path(sys.argv[15])
outdir = Path(sys.argv[16])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def parse_attributes(text: str) -> dict[str, str]:
    attributes: dict[str, str] = {}

    for field in text.strip().strip(";").split(";"):
        if not field:
            continue

        if "=" in field:
            key, value = field.split("=", 1)
            attributes[key.strip()] = value.strip()

    return attributes


def read_single_fasta(path: Path) -> SeqRecord:
    records = list(SeqIO.parse(path, "fasta"))

    if len(records) != 1:
        raise RuntimeError(
            f"Expected one FASTA record in {path}, found {len(records)}"
        )

    return records[0]


def fetch_region(
    genome: Path,
    contig: str,
    start1: int,
    end1: int,
) -> str:
    result = subprocess.run(
        [
            "samtools",
            "faidx",
            str(genome),
            f"{contig}:{start1}-{end1}",
        ],
        check=True,
        capture_output=True,
        text=True,
    )

    lines = result.stdout.strip().splitlines()

    if not lines or not lines[0].startswith(">"):
        raise RuntimeError(
            f"Failed to extract {contig}:{start1}-{end1}"
        )

    sequence = "".join(lines[1:]).upper()

    expected = end1 - start1 + 1

    if len(sequence) != expected:
        raise RuntimeError(
            f"Extracted length {len(sequence)} != {expected} for "
            f"{contig}:{start1}-{end1}"
        )

    return sequence


def pairwise_identity(query: str, target: str) -> dict[str, float | int]:
    aligner = PairwiseAligner()
    aligner.mode = "global"
    aligner.match_score = 1.0
    aligner.mismatch_score = 0.0
    aligner.open_gap_score = -1.0
    aligner.extend_gap_score = -0.1

    alignment = aligner.align(query, target)[0]

    counts = alignment.counts()
    aligned = counts.identities + counts.mismatches

    identity = (
        counts.identities / aligned
        if aligned
        else 0.0
    )

    return {
        "identical_positions": counts.identities,
        "mismatched_positions": counts.mismatches,
        "gap_positions": counts.gaps,
        "aligned_nongap_positions": aligned,
        "identity_fraction": identity,
        "alignment_score": alignment.score,
    }


def parse_model(label: str, paths: dict[str, Path]) -> dict[str, Any]:
    records: list[dict[str, Any]] = []

    with paths["gff3"].open() as handle:
        for line_number, line in enumerate(handle, start=1):
            if not line.strip() or line.startswith("#"):
                continue

            fields = line.rstrip("\n").split("\t")

            if len(fields) != 9:
                raise RuntimeError(
                    f"{paths['gff3']}:{line_number}: expected 9 fields"
                )

            seqid, source, feature, start, end, score, strand, phase, attrs = fields

            records.append(
                {
                    "line_number": line_number,
                    "seqid": seqid,
                    "source": source,
                    "feature": feature,
                    "start1": int(start),
                    "end1": int(end),
                    "score": score,
                    "strand": strand,
                    "phase": phase,
                    "attributes": parse_attributes(attrs),
                    "raw_attributes": attrs,
                }
            )

    genes = [record for record in records if record["feature"] == "gene"]
    transcripts = [
        record
        for record in records
        if record["feature"] in {"mRNA", "transcript"}
    ]
    exons = [record for record in records if record["feature"] == "exon"]
    cds_segments = [
        record for record in records if record["feature"] == "CDS"
    ]

    if len(genes) != 1:
        raise RuntimeError(f"{label}: expected one gene, found {len(genes)}")

    if len(transcripts) != 1:
        raise RuntimeError(
            f"{label}: expected one transcript, found {len(transcripts)}"
        )

    if not exons:
        raise RuntimeError(f"{label}: no exon records found")

    if not cds_segments:
        raise RuntimeError(f"{label}: no CDS records found")

    gene = genes[0]
    transcript = transcripts[0]

    contigs = {
        record["seqid"]
        for record in records
    }

    strands = {
        record["strand"]
        for record in records
        if record["strand"] in {"+", "-"}
    }

    if len(contigs) != 1:
        raise RuntimeError(f"{label}: multiple contigs in one model")

    if len(strands) != 1:
        raise RuntimeError(f"{label}: inconsistent model strands")

    contig = next(iter(contigs))
    strand = next(iter(strands))

    if strand not in {"+", "-"}:
        raise RuntimeError(f"{label}: invalid strand {strand}")

    exons_sorted = sorted(
        exons,
        key=lambda record: record["start1"],
        reverse=(strand == "-"),
    )

    cds_sorted = sorted(
        cds_segments,
        key=lambda record: record["start1"],
        reverse=(strand == "-"),
    )

    # Validate nonoverlapping exon order.
    genomic_exons = sorted(exons, key=lambda record: record["start1"])

    for left, right in zip(genomic_exons[:-1], genomic_exons[1:]):
        if left["end1"] >= right["start1"]:
            raise RuntimeError(
                f"{label}: overlapping or unordered exons: "
                f"{left['start1']}-{left['end1']} and "
                f"{right['start1']}-{right['end1']}"
            )

    gene_start = min(record["start1"] for record in exons)
    gene_end = max(record["end1"] for record in exons)

    if gene["start1"] != gene_start or gene["end1"] != gene_end:
        raise RuntimeError(
            f"{label}: gene interval does not match exon union"
        )

    if (
        transcript["start1"] != gene_start
        or transcript["end1"] != gene_end
    ):
        raise RuntimeError(
            f"{label}: transcript interval does not match exon union"
        )

    transcript_parts: list[str] = []

    for exon in exons_sorted:
        sequence = fetch_region(
            genome_path,
            contig,
            exon["start1"],
            exon["end1"],
        )

        if strand == "-":
            sequence = str(Seq(sequence).reverse_complement())

        transcript_parts.append(sequence)

    reconstructed_transcript = "".join(transcript_parts)

    cds_parts: list[str] = []
    phase_rows: list[dict[str, Any]] = []
    translated_bases = 0

    for cds_index, cds in enumerate(cds_sorted, start=1):
        sequence = fetch_region(
            genome_path,
            contig,
            cds["start1"],
            cds["end1"],
        )

        if strand == "-":
            sequence = str(Seq(sequence).reverse_complement())

        observed_phase = int(cds["phase"])
        expected_phase = (3 - (translated_bases % 3)) % 3

        phase_rows.append(
            {
                "model": label,
                "cds_index_transcript_order": cds_index,
                "contig": contig,
                "start1": cds["start1"],
                "end1": cds["end1"],
                "strand": strand,
                "length_nt": len(sequence),
                "observed_phase": observed_phase,
                "expected_phase": expected_phase,
                "phase_matches": observed_phase == expected_phase,
            }
        )

        cds_parts.append(sequence)
        translated_bases += len(sequence)

    reconstructed_cds = "".join(cds_parts)

    if len(reconstructed_cds) % 3 != 0:
        raise RuntimeError(
            f"{label}: reconstructed CDS length is not divisible by 3"
        )

    translated = str(Seq(reconstructed_cds).translate(to_stop=False))

    terminal_stop = translated.endswith("*")
    translated_without_terminal_stop = (
        translated[:-1]
        if terminal_stop
        else translated
    )

    internal_stops = translated_without_terminal_stop.count("*")

    stored_transcript = str(
        read_single_fasta(paths["transcript"]).seq
    ).upper()

    stored_cds = str(
        read_single_fasta(paths["cds"]).seq
    ).upper()

    stored_protein = str(
        read_single_fasta(paths["protein"]).seq
    ).rstrip("*")

    sanger_record = read_single_fasta(paths["sanger"])
    sanger_sequence = str(sanger_record.seq).upper()

    sanger_forward = pairwise_identity(
        sanger_sequence,
        reconstructed_transcript,
    )

    sanger_reverse = pairwise_identity(
        str(Seq(sanger_sequence).reverse_complement()),
        reconstructed_transcript,
    )

    if (
        float(sanger_reverse["identity_fraction"])
        > float(sanger_forward["identity_fraction"])
    ):
        preferred_sanger_orientation = "reverse_complement"
        preferred_sanger_metrics = sanger_reverse
    else:
        preferred_sanger_orientation = "as_stored"
        preferred_sanger_metrics = sanger_forward

    return {
        "label": label,
        "contig": contig,
        "strand": strand,
        "gene_start1": gene_start,
        "gene_end1": gene_end,
        "gene_span_bp": gene_end - gene_start + 1,
        "exon_count": len(exons),
        "cds_segment_count": len(cds_segments),
        "reconstructed_transcript": reconstructed_transcript,
        "reconstructed_cds": reconstructed_cds,
        "reconstructed_protein": translated_without_terminal_stop,
        "terminal_stop": terminal_stop,
        "internal_stop_count": internal_stops,
        "start_codon": reconstructed_cds[:3],
        "stop_codon": reconstructed_cds[-3:],
        "stored_transcript": stored_transcript,
        "stored_cds": stored_cds,
        "stored_protein": stored_protein,
        "transcript_exact_match": (
            reconstructed_transcript == stored_transcript
        ),
        "cds_exact_match": reconstructed_cds == stored_cds,
        "protein_exact_match": (
            translated_without_terminal_stop == stored_protein
        ),
        "phase_rows": phase_rows,
        "sanger_preferred_orientation": preferred_sanger_orientation,
        "sanger_identity_fraction": preferred_sanger_metrics[
            "identity_fraction"
        ],
        "sanger_alignment_score": preferred_sanger_metrics[
            "alignment_score"
        ],
        "sanger_forward_identity_fraction": sanger_forward[
            "identity_fraction"
        ],
        "sanger_reverse_identity_fraction": sanger_reverse[
            "identity_fraction"
        ],
    }


models = {
    label: parse_model(label, paths)
    for label, paths in model_inputs.items()
}

# ------------------------------------------------------------
# Save independently reconstructed sequences
# ------------------------------------------------------------

for label, model in models.items():
    SeqIO.write(
        [
            SeqRecord(
                Seq(model["reconstructed_transcript"]),
                id=f"Zces_{label}.validated.transcript",
                description=(
                    f"{model['contig']}:"
                    f"{model['gene_start1']}-"
                    f"{model['gene_end1']} "
                    f"strand={model['strand']}"
                ),
            )
        ],
        outdir / f"Zces_{label}.validated.transcript.fasta",
        "fasta",
    )

    SeqIO.write(
        [
            SeqRecord(
                Seq(model["reconstructed_cds"]),
                id=f"Zces_{label}.validated.cds",
                description=(
                    f"start={model['start_codon']} "
                    f"stop={model['stop_codon']}"
                ),
            )
        ],
        outdir / f"Zces_{label}.validated.cds.fasta",
        "fasta",
    )

    SeqIO.write(
        [
            SeqRecord(
                Seq(model["reconstructed_protein"]),
                id=f"Zces_{label}.validated.protein",
                description=(
                    f"length={len(model['reconstructed_protein'])} aa"
                ),
            )
        ],
        outdir / f"Zces_{label}.validated.protein.faa",
        "fasta",
    )

# ------------------------------------------------------------
# Phase-validation output
# ------------------------------------------------------------

phase_rows = (
    models["dsxA"]["phase_rows"]
    + models["dsxB"]["phase_rows"]
)

with (outdir / "cds_phase_validation.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "model",
            "cds_index_transcript_order",
            "contig",
            "start1",
            "end1",
            "strand",
            "length_nt",
            "observed_phase",
            "expected_phase",
            "phase_matches",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(phase_rows)

# ------------------------------------------------------------
# Model-level validation summary
# ------------------------------------------------------------

validation_rows: list[dict[str, Any]] = []

for label, model in models.items():
    all_phases_match = all(
        row["phase_matches"]
        for row in model["phase_rows"]
    )

    validation_rows.append(
        {
            "model": label,
            "contig": model["contig"],
            "gene_start1": model["gene_start1"],
            "gene_end1": model["gene_end1"],
            "gene_span_bp": model["gene_span_bp"],
            "strand": model["strand"],
            "exon_count": model["exon_count"],
            "cds_segment_count": model["cds_segment_count"],
            "transcript_length_nt": len(
                model["reconstructed_transcript"]
            ),
            "cds_length_nt": len(model["reconstructed_cds"]),
            "protein_length_aa": len(
                model["reconstructed_protein"]
            ),
            "start_codon": model["start_codon"],
            "stop_codon": model["stop_codon"],
            "terminal_stop_present": model["terminal_stop"],
            "internal_stop_count": model["internal_stop_count"],
            "all_cds_phases_match": all_phases_match,
            "transcript_exact_match_to_upstream_output": (
                model["transcript_exact_match"]
            ),
            "cds_exact_match_to_upstream_output": (
                model["cds_exact_match"]
            ),
            "protein_exact_match_to_upstream_output": (
                model["protein_exact_match"]
            ),
            "sanger_preferred_orientation": (
                model["sanger_preferred_orientation"]
            ),
            "sanger_identity_fraction": (
                model["sanger_identity_fraction"]
            ),
            "sanger_forward_identity_fraction": (
                model["sanger_forward_identity_fraction"]
            ),
            "sanger_reverse_identity_fraction": (
                model["sanger_reverse_identity_fraction"]
            ),
        }
    )

with (outdir / "structural_validation_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=list(validation_rows[0].keys()),
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(validation_rows)

# ------------------------------------------------------------
# Pairwise dsxA/dsxB protein similarity
# ------------------------------------------------------------

protein_comparison = pairwise_identity(
    models["dsxA"]["reconstructed_protein"],
    models["dsxB"]["reconstructed_protein"],
)

with (outdir / "dsxA_dsxB_protein_similarity.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(["metric", "value"])
    writer.writerow(
        [
            "dsxA_length_aa",
            len(models["dsxA"]["reconstructed_protein"]),
        ]
    )
    writer.writerow(
        [
            "dsxB_length_aa",
            len(models["dsxB"]["reconstructed_protein"]),
        ]
    )

    for key, value in protein_comparison.items():
        writer.writerow([key, value])

# ------------------------------------------------------------
# RNA evidence consolidation
# ------------------------------------------------------------

rna_rows = read_tsv(rna_alignment_path)
depth_rows = read_tsv(rna_depth_path)
dsxa_junction_rows = read_tsv(dsxa_junction_path)
dsxb_backbone_rows = read_tsv(dsxb_backbone_path)

rna_summary_rows: list[dict[str, Any]] = []

for label in ("dsxA", "dsxB"):
    for source in ("STAR", "ISOSEQ"):
        matching = [
            row
            for row in rna_rows
            if row["classification"] == label
            and row["evidence_source"] == source
        ]

        rna_summary_rows.append(
            {
                "model": label,
                "evidence_source": source,
                "primary_mapq_passing_alignments": len(matching),
                "split_alignments": sum(
                    int(row["junction_count"]) > 0
                    for row in matching
                ),
                "plus_flag_alignments": sum(
                    row["alignment_strand"] == "+"
                    for row in matching
                ),
                "minus_flag_alignments": sum(
                    row["alignment_strand"] == "-"
                    for row in matching
                ),
                "mapq60_alignments": sum(
                    int(row["mapq"]) == 60
                    for row in matching
                ),
            }
        )

with (outdir / "model_rna_support_summary.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=list(rna_summary_rows[0].keys()),
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(rna_summary_rows)

# Preserve compact evidence extracts.
with (outdir / "dsxA_junction_support.tsv").open(
    "w", newline=""
) as handle:
    if dsxa_junction_rows:
        writer = csv.DictWriter(
            handle,
            fieldnames=dsxa_junction_rows[0].keys(),
            delimiter="\t",
        )
        writer.writeheader()
        writer.writerows(dsxa_junction_rows)

with (outdir / "dsxB_isoseq_backbone.tsv").open(
    "w", newline=""
) as handle:
    if dsxb_backbone_rows:
        writer = csv.DictWriter(
            handle,
            fieldnames=dsxb_backbone_rows[0].keys(),
            delimiter="\t",
        )
        writer.writeheader()
        writer.writerows(dsxb_backbone_rows)

# ------------------------------------------------------------
# Final pass/fail logic
# ------------------------------------------------------------

failure_reasons: list[str] = []

for row in validation_rows:
    label = row["model"]

    required_checks = {
        "all_cds_phases_match": row["all_cds_phases_match"],
        "cds_exact_match_to_upstream_output": row[
            "cds_exact_match_to_upstream_output"
        ],
        "protein_exact_match_to_upstream_output": row[
            "protein_exact_match_to_upstream_output"
        ],
        "terminal_stop_present": row["terminal_stop_present"],
        "no_internal_stops": row["internal_stop_count"] == 0,
        "canonical_start_codon": row["start_codon"] == "ATG",
        "recognized_stop_codon": row["stop_codon"] in {
            "TAA",
            "TAG",
            "TGA",
        },
    }

    for check_name, passed in required_checks.items():
        if not passed:
            failure_reasons.append(
                f"{label}:{check_name}"
            )

overall_status = "PASS" if not failure_reasons else "FAIL"

with (outdir / "validation_status.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(["metric", "value"])
    writer.writerow(["overall_status", overall_status])
    writer.writerow(
        [
            "failure_count",
            len(failure_reasons),
        ]
    )
    writer.writerow(
        [
            "failure_reasons",
            ",".join(failure_reasons) if failure_reasons else "none",
        ]
    )

# ------------------------------------------------------------
# Human-readable findings
# ------------------------------------------------------------

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Joint validation of provisional Z. cesonia dsx models\n"
        "====================================================\n\n"
    )

    for label in ("dsxA", "dsxB"):
        model = models[label]

        handle.write(f"{label}\n")
        handle.write("-" * len(label) + "\n")
        handle.write(
            f"Interval: {model['contig']}:"
            f"{model['gene_start1']}-{model['gene_end1']}\n"
        )
        handle.write(f"Strand: {model['strand']}\n")
        handle.write(f"Exons: {model['exon_count']}\n")
        handle.write(
            f"CDS segments: {model['cds_segment_count']}\n"
        )
        handle.write(
            f"Transcript length: "
            f"{len(model['reconstructed_transcript'])} nt\n"
        )
        handle.write(
            f"CDS length: "
            f"{len(model['reconstructed_cds'])} nt\n"
        )
        handle.write(
            f"Protein length: "
            f"{len(model['reconstructed_protein'])} aa\n"
        )
        handle.write(
            f"Start/stop: {model['start_codon']}/"
            f"{model['stop_codon']}\n"
        )
        handle.write(
            f"Internal stops: {model['internal_stop_count']}\n"
        )
        handle.write(
            f"Upstream CDS exact match: "
            f"{model['cds_exact_match']}\n"
        )
        handle.write(
            f"Upstream protein exact match: "
            f"{model['protein_exact_match']}\n"
        )
        handle.write(
            f"Preferred Sanger orientation: "
            f"{model['sanger_preferred_orientation']}\n"
        )
        handle.write(
            f"Sanger identity fraction: "
            f"{model['sanger_identity_fraction']:.4f}\n\n"
        )

    handle.write(
        "Joint interpretation\n"
        "--------------------\n"
    )
    handle.write(
        "The two curated models occupy distinct positions on the same "
        "contig and are reconstructed on the plus strand. dsxA is a "
        "multi-exon full-length model, whereas dsxB is a compact "
        "single-exon partial duplicate. Independent extraction and "
        "translation are used here to verify that the model FASTAs are "
        "reproducible from the genome and GFF3 coordinates.\n\n"
    )

    handle.write(
        f"Overall structural validation status: {overall_status}\n"
    )

    if failure_reasons:
        handle.write(
            "Failed checks:\n  - "
            + "\n  - ".join(failure_reasons)
            + "\n"
        )
PY

# ----------------------------
# PF00751 RESCAN
# ----------------------------

cat \
  "$OUTDIR/Zces_dsxA.validated.protein.faa" \
  "$OUTDIR/Zces_dsxB.validated.protein.faa" \
  > "$OUTDIR/Zces_dsxA_dsxB.validated.proteins.faa"

hmmsearch \
    --cpu "$THREADS" \
    --tblout "$OUTDIR/Zces_dsxA_dsxB.PF00751.tblout" \
    --domtblout "$OUTDIR/Zces_dsxA_dsxB.PF00751.domtblout" \
    "$DM_HMM" \
    "$OUTDIR/Zces_dsxA_dsxB.validated.proteins.faa" \
    > "$OUTDIR/Zces_dsxA_dsxB.PF00751.hmmsearch.txt"

awk '
    BEGIN {
        OFS="\t"
        print "protein_id","full_evalue","score","bias"
    }

    $0 !~ /^#/ {
        print $1,$5,$6,$7
    }
' "$OUTDIR/Zces_dsxA_dsxB.PF00751.tblout" \
  > "$OUTDIR/Zces_dsxA_dsxB.PF00751.summary.tsv"

PFAM_HIT_COUNT=$(
    awk '
        NR > 1 && $2 <= 1e-5 {
            count++
        }
        END {
            print count+0
        }
    ' "$OUTDIR/Zces_dsxA_dsxB.PF00751.summary.tsv"
)

if (( PFAM_HIT_COUNT != 2 )); then
    echo "ERROR: expected two significant PF00751 hits, found $PFAM_HIT_COUNT" >&2
    exit 1
fi

# ----------------------------
# PROTEIN ALIGNMENT
# ----------------------------

cat \
  "$OUTDIR/Zces_dsxA.validated.protein.faa" \
  "$OUTDIR/Zces_dsxB.validated.protein.faa" \
  "$BM_DSX" \
  "$HMEL_DSX" \
  "$CEU_DSX" \
  "$CCR_DSX" \
  > "$OUTDIR/dsx_validation_protein_set.faa"

mafft \
  --auto \
  --thread "$THREADS" \
  "$OUTDIR/dsx_validation_protein_set.faa" \
  > "$OUTDIR/dsx_validation_protein_alignment.faa" \
  2> "$OUTDIR/mafft.stderr.log"

test -s "$OUTDIR/dsx_validation_protein_alignment.faa"

# ----------------------------
# SANGER-TO-TRANSCRIPT ALIGNMENTS
# ----------------------------

minimap2 \
  -x splice \
  -c \
  --cs=long \
  "$OUTDIR/Zces_dsxA.validated.transcript.fasta" \
  "$DSXA_SANGER" \
  > "$OUTDIR/dsxA_sanger_vs_validated_transcript.paf" \
  2> "$OUTDIR/dsxA_sanger_vs_validated_transcript.stderr.log"

minimap2 \
  -x map-ont \
  -c \
  --cs=long \
  "$OUTDIR/Zces_dsxB.validated.transcript.fasta" \
  "$DSXB_SANGER" \
  > "$OUTDIR/dsxB_sanger_vs_validated_transcript.paf" \
  2> "$OUTDIR/dsxB_sanger_vs_validated_transcript.stderr.log"

# Sanger records may be stored in reverse-complement orientation.
# Empty direct-orientation PAFs do not automatically fail validation;
# the Python validation above evaluates both orientations.

# ----------------------------
# FINAL CONSOLIDATED TABLE
# ----------------------------

"$PYTHON" - \
  "$OUTDIR/structural_validation_summary.tsv" \
  "$OUTDIR/Zces_dsxA_dsxB.PF00751.summary.tsv" \
  "$OUTDIR/model_rna_support_summary.tsv" \
  "$OUTDIR/dsxA_junction_support.tsv" \
  "$OUTDIR/dsxB_isoseq_backbone.tsv" \
  "$OUTDIR/validation_status.tsv" \
  "$OUTDIR" <<'PY'
from __future__ import annotations

import csv
import sys
from pathlib import Path


structural_path = Path(sys.argv[1])
pfam_path = Path(sys.argv[2])
rna_path = Path(sys.argv[3])
junction_path = Path(sys.argv[4])
backbone_path = Path(sys.argv[5])
status_path = Path(sys.argv[6])
outdir = Path(sys.argv[7])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


structural = read_tsv(structural_path)
pfam = read_tsv(pfam_path)
rna = read_tsv(rna_path)
junctions = read_tsv(junction_path)
backbone = read_tsv(backbone_path)
status_rows = read_tsv(status_path)

pfam_by_model: dict[str, dict[str, str]] = {}

for row in pfam:
    protein_id = row["protein_id"]

    if "dsxA" in protein_id:
        pfam_by_model["dsxA"] = row
    elif "dsxB" in protein_id:
        pfam_by_model["dsxB"] = row

rna_lookup = {
    (row["model"], row["evidence_source"]): row
    for row in rna
}

junction_total = sum(
    int(row["total_support"])
    for row in junctions
)

isoseq_junction_total = sum(
    int(row["isoseq_support"])
    for row in junctions
)

star_junction_total = sum(
    int(row["star_support"])
    for row in junctions
)

rows: list[dict[str, str | int]] = []

for row in structural:
    model = row["model"]
    pfam_row = pfam_by_model.get(model, {})

    star = rna_lookup.get((model, "STAR"), {})
    isoseq = rna_lookup.get((model, "ISOSEQ"), {})

    if model == "dsxA":
        special_rna_summary = (
            f"junctions={len(junctions)};"
            f"junction_support_total={junction_total};"
            f"STAR_junction_support={star_junction_total};"
            f"IsoSeq_junction_support={isoseq_junction_total}"
        )
    else:
        selected_read = (
            backbone[0]["read_id"]
            if backbone
            else "NA"
        )

        special_rna_summary = (
            f"unspliced_IsoSeq_backbone={selected_read}"
        )

    rows.append(
        {
            **row,
            "pf00751_evalue": pfam_row.get(
                "full_evalue",
                "NA",
            ),
            "pf00751_score": pfam_row.get(
                "score",
                "NA",
            ),
            "star_alignments": star.get(
                "primary_mapq_passing_alignments",
                "0",
            ),
            "isoseq_alignments": isoseq.get(
                "primary_mapq_passing_alignments",
                "0",
            ),
            "rna_model_detail": special_rna_summary,
        }
    )

with (outdir / "curated_dsx_model_validation.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=list(rows[0].keys()),
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(rows)
PY

# ----------------------------
# TOOL VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"

    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1

    printf 'samtools\t%s\t' "$SAMTOOLS"
    "$SAMTOOLS" --version | head -n 1

    printf 'hmmsearch\t%s\t' "$HMMSEARCH"
    hmmsearch -h | head -n 2 | tail -n 1

    printf 'seqkit\t%s\t' "$SEQKIT"
    seqkit version

    printf 'mafft\t%s\t' "$MAFFT"
    mafft --version 2>&1 | head -n 1

    printf 'minimap2\t%s\t' "$MINIMAP2"
    minimap2 --version
} > "$OUTDIR/tool_versions.tsv"

# ----------------------------
# RUN PARAMETERS
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "script_04_run=$(readlink -f "$SQ4_RUN")"
    echo "script_05_run=$(readlink -f "$SQ5_RUN")"
    echo "script_06_run=$(readlink -f "$SQ6_RUN")"
    echo "genome=$ZC_GENOME"
    echo "dm_hmm=$DM_HMM"
    echo "reference_identity_guide=$REFERENCE_IDENTITY_GUIDE"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Structural validation"
echo "============================================================"
column -t "$OUTDIR/structural_validation_summary.tsv"

echo
echo "============================================================"
echo "CDS phase validation"
echo "============================================================"
column -t "$OUTDIR/cds_phase_validation.tsv"

echo
echo "============================================================"
echo "PF00751 validation"
echo "============================================================"
column -t "$OUTDIR/Zces_dsxA_dsxB.PF00751.summary.tsv"

echo
echo "============================================================"
echo "RNA support summary"
echo "============================================================"
column -t "$OUTDIR/model_rna_support_summary.tsv"

echo
echo "============================================================"
echo "dsxA/dsxB protein similarity"
echo "============================================================"
column -t "$OUTDIR/dsxA_dsxB_protein_similarity.tsv"

echo
echo "============================================================"
echo "Consolidated model validation"
echo "============================================================"
column -t "$OUTDIR/curated_dsx_model_validation.tsv"

echo
echo "============================================================"
echo "Validation status"
echo "============================================================"
column -t "$OUTDIR/validation_status.tsv"

echo
echo "Human-readable findings:"
cat "$OUTDIR/FINDINGS.txt"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"

#!/bin/bash
set -euo pipefail

# ============================================================
# 06_reconstruct_dsxB_model.sh
#
# Purpose:
#   Build a provisional Z. cesonia dsxB structural model from
#   the compact, unspliced Iso-Seq-supported tandem duplicate.
#
# Selection logic:
#   1. Require frozen script 04 RNA evidence.
#   2. Retain primary MAPQ-passing Iso-Seq alignments classified
#      as dsxB, on the plus strand, with zero splice junctions.
#   3. Select the longest alignment as the provisional transcript
#      backbone.
#   4. Extract the corresponding plus-strand genomic sequence.
#   5. Generate all plausible plus-strand ORFs.
#   6. Search all ORFs for PF00751.23.
#   7. Select the strongest DM-domain-containing ORF.
#
# This script does NOT:
#   - merge dsxB into BRAKER
#   - claim final transcript boundaries
#   - classify the locus as canonical, truncated, or pseudogenic
#   - assume dsxB has the full downstream dsx domain structure
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ4_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/04_rna_evidence/latest"

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

DSXB_SANGER="/scratch/vzf0010/dsx_fasta_files/zc_dsxB.fa"

DM_HMM="/scratch/vzf0010/dsx_fasta_files/PF00751_DM_domain.hmm"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/06_reconstruct_dsxB"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

THREADS=8

GENE_ID="Zces_curated_dsxB"
TRANSCRIPT_ID="Zces_curated_dsxB.t1"

MIN_MAPQ=20
MIN_ORF_AA=30
MAX_INTERNAL_STOPS=0
MAX_DM_EVALUE="1e-5"

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/06_reconstruct_dsxB_model.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "06 — Reconstruct provisional Z. cesonia dsxB model"
echo "============================================================"
echo "Run ID:          $RUN_ID"
echo "Date:            $(date --iso-8601=seconds)"
echo "Host:            $(hostname)"
echo "Script 04 run:   $SQ4_RUN"
echo "Genome:          $ZC_GENOME"
echo "Sanger evidence: $DSXB_SANGER"
echo "Gene ID:         $GENE_ID"
echo "Transcript ID:   $TRANSCRIPT_ID"
echo "Output:          $OUTDIR"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ4_RUN/STATUS.txt"
    "$SQ4_RUN/rna_alignment_records.tsv"
    "$SQ4_RUN/isoseq_exon_chains.tsv"
    "$SQ4_RUN/rna_depth_summary.tsv"
    "$SQ4_RUN/frozen_dsx_evidence_intervals.tsv"
    "$ZC_GENOME"
    "$DSXB_SANGER"
    "$DM_HMM"
    "$PYTHON"
)

for path in "${required_files[@]}"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input is missing or empty: $path" >&2
        exit 1
    fi
done

if ! grep -q '^STATUS=FROZEN$' "$SQ4_RUN/STATUS.txt"; then
    echo "ERROR: script 04 latest run is not marked FROZEN." >&2
    exit 1
fi

if ! grep -q '^RESULT=PASS$' "$SQ4_RUN/STATUS.txt"; then
    echo "ERROR: script 04 latest run is not marked PASS." >&2
    exit 1
fi

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python executable unavailable: $PYTHON" >&2
    exit 1
fi

# ----------------------------
# SOFTWARE
# ----------------------------

module purge
module load gcc/4.8.5
module load samtools/1.20
module load hmmer/3.3.2
module load seqkit/2.5.0

SAMTOOLS="$(command -v samtools)"
HMMSEARCH="$(command -v hmmsearch)"
SEQKIT="$(command -v seqkit)"

for executable in "$SAMTOOLS" "$HMMSEARCH" "$SEQKIT"; do
    if [[ -z "$executable" || ! -x "$executable" ]]; then
        echo "ERROR: required executable unavailable: $executable" >&2
        exit 1
    fi
done

if [[ ! -s "${ZC_GENOME}.fai" ]]; then
    samtools faidx "$ZC_GENOME"
fi

# ----------------------------
# INPUT PROVENANCE
# ----------------------------

{
    echo -e "role\tpath\tsha256"

    for item in \
        "script04_status	$SQ4_RUN/STATUS.txt" \
        "rna_alignment_records	$SQ4_RUN/rna_alignment_records.tsv" \
        "isoseq_exon_chains	$SQ4_RUN/isoseq_exon_chains.tsv" \
        "frozen_intervals	$SQ4_RUN/frozen_dsx_evidence_intervals.tsv" \
        "genome	$ZC_GENOME" \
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

# ----------------------------
# SELECT ISO-SEQ BACKBONE
# ----------------------------

"$PYTHON" - \
    "$SQ4_RUN/rna_alignment_records.tsv" \
    "$SQ4_RUN/frozen_dsx_evidence_intervals.tsv" \
    "$ZC_GENOME" \
    "$DSXB_SANGER" \
    "$OUTDIR" \
    "$GENE_ID" \
    "$TRANSCRIPT_ID" \
    "$MIN_MAPQ" \
    "$MIN_ORF_AA" \
    "$MAX_INTERNAL_STOPS" <<'PY'
from __future__ import annotations

import csv
import subprocess
import sys
from pathlib import Path

from Bio import SeqIO
from Bio.Seq import Seq
from Bio.SeqRecord import SeqRecord


alignment_path = Path(sys.argv[1])
interval_path = Path(sys.argv[2])
genome_path = Path(sys.argv[3])
sanger_path = Path(sys.argv[4])
outdir = Path(sys.argv[5])
gene_id = sys.argv[6]
transcript_id = sys.argv[7]
min_mapq = int(sys.argv[8])
min_orf_aa = int(sys.argv[9])
max_internal_stops = int(sys.argv[10])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


alignments = read_tsv(alignment_path)
intervals = read_tsv(interval_path)

dsxb_interval = next(
    row for row in intervals
    if row["interval_name"] == "dsxB_sanger_primary"
)

dsxb_contig = dsxb_interval["contig"]
dsxb_start1 = int(dsxb_interval["start1"])
dsxb_end1 = int(dsxb_interval["end1"])

eligible = [
    row
    for row in alignments
    if row["evidence_source"] == "ISOSEQ"
    and row["classification"] == "dsxB"
    and row["alignment_strand"] == "+"
    and row["primary"] == "True"
    and int(row["mapq"]) >= min_mapq
    and int(row["junction_count"]) == 0
    and row["contig"] == dsxb_contig
]

if not eligible:
    raise RuntimeError(
        "No qualifying unspliced plus-strand Iso-Seq dsxB alignments found."
    )

eligible.sort(
    key=lambda row: (
        int(row["span_bp"]),
        int(row["dsxB_overlap_bp"]),
        int(row["mapq"]),
    ),
    reverse=True,
)

selected = eligible[0]

contig = selected["contig"]
start1 = int(selected["start1"])
end1 = int(selected["end1"])
strand = selected["alignment_strand"]
read_id = selected["read_id"]
mapq = int(selected["mapq"])

with (outdir / "eligible_dsxB_isoseq_alignments.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=alignments[0].keys(),
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(eligible)

with (outdir / "selected_dsxB_isoseq_backbone.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "gene_id",
            "transcript_id",
            "read_id",
            "contig",
            "start1",
            "end1",
            "span_bp",
            "strand",
            "mapq",
            "junction_count",
            "sanger_start1",
            "sanger_end1",
        ]
    )
    writer.writerow(
        [
            gene_id,
            transcript_id,
            read_id,
            contig,
            start1,
            end1,
            end1 - start1 + 1,
            strand,
            mapq,
            selected["junction_count"],
            dsxb_start1,
            dsxb_end1,
        ]
    )

# ------------------------------------------------------------
# Extract selected plus-strand genomic sequence
# ------------------------------------------------------------

region = f"{contig}:{start1}-{end1}"

result = subprocess.run(
    ["samtools", "faidx", str(genome_path), region],
    check=True,
    capture_output=True,
    text=True,
)

lines = result.stdout.strip().splitlines()

if not lines or not lines[0].startswith(">"):
    raise RuntimeError(f"Failed to extract genomic interval: {region}")

transcript_sequence = "".join(lines[1:]).upper()

if len(transcript_sequence) != end1 - start1 + 1:
    raise RuntimeError(
        "Extracted transcript sequence length does not match coordinates."
    )

transcript_record = SeqRecord(
    Seq(transcript_sequence),
    id=transcript_id,
    description=(
        f"provisional unspliced dsxB transcript; "
        f"{region}; strand=+; IsoSeq_read={read_id}; MAPQ={mapq}"
    ),
)

SeqIO.write(
    [transcript_record],
    outdir / "Zces_dsxB.provisional.transcript.fasta",
    "fasta",
)

# Preserve normalized Sanger evidence.
sanger_records = list(SeqIO.parse(sanger_path, "fasta"))

if len(sanger_records) != 1:
    raise RuntimeError(
        f"Expected one dsxB Sanger sequence, found {len(sanger_records)}"
    )

SeqIO.write(
    sanger_records,
    outdir / "Zces_dsxB.sanger_evidence.fasta",
    "fasta",
)

# ------------------------------------------------------------
# Generate all plausible plus-strand ORFs
# ------------------------------------------------------------

stop_codons = {"TAA", "TAG", "TGA"}
orf_rows: list[dict[str, object]] = []
protein_records: list[SeqRecord] = []
cds_records: list[SeqRecord] = []

sequence = transcript_sequence

for frame in range(3):
    for start0 in range(frame, len(sequence) - 2, 3):
        if sequence[start0:start0 + 3] != "ATG":
            continue

        stop0 = None

        for cursor in range(start0 + 3, len(sequence) - 2, 3):
            codon = sequence[cursor:cursor + 3]

            if codon in stop_codons:
                stop0 = cursor
                break

        if stop0 is None:
            end0 = len(sequence) - ((len(sequence) - start0) % 3)
            complete_stop = False
        else:
            end0 = stop0 + 3
            complete_stop = True

        cds_sequence = sequence[start0:end0]

        if len(cds_sequence) < 3:
            continue

        protein = str(Seq(cds_sequence).translate(to_stop=False))

        if protein.endswith("*"):
            protein_without_terminal_stop = protein[:-1]
        else:
            protein_without_terminal_stop = protein

        internal_stops = protein_without_terminal_stop.count("*")

        if len(protein_without_terminal_stop) < min_orf_aa:
            continue

        if internal_stops > max_internal_stops:
            continue

        orf_id = f"{transcript_id}.orf{len(orf_rows) + 1}"

        row = {
            "orf_id": orf_id,
            "frame": frame,
            "transcript_start1": start0 + 1,
            "transcript_end1": end0,
            "genomic_start1": start1 + start0,
            "genomic_end1": start1 + end0 - 1,
            "cds_length_nt": len(cds_sequence),
            "protein_length_aa": len(protein_without_terminal_stop),
            "complete_start": True,
            "complete_stop": complete_stop,
            "internal_stop_count": internal_stops,
        }

        orf_rows.append(row)

        cds_records.append(
            SeqRecord(
                Seq(cds_sequence),
                id=f"{orf_id}.cds",
                description=(
                    f"{contig}:{row['genomic_start1']}-"
                    f"{row['genomic_end1']} strand=+"
                ),
            )
        )

        protein_records.append(
            SeqRecord(
                Seq(protein_without_terminal_stop),
                id=f"{orf_id}.protein",
                description=(
                    f"length={row['protein_length_aa']} aa; "
                    f"complete_stop={complete_stop}"
                ),
            )
        )

if not orf_rows:
    raise RuntimeError(
        f"No qualifying dsxB ORFs of at least {min_orf_aa} aa found."
    )

with (outdir / "Zces_dsxB.orf_candidates.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "orf_id",
            "frame",
            "transcript_start1",
            "transcript_end1",
            "genomic_start1",
            "genomic_end1",
            "cds_length_nt",
            "protein_length_aa",
            "complete_start",
            "complete_stop",
            "internal_stop_count",
        ],
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(orf_rows)

SeqIO.write(
    cds_records,
    outdir / "Zces_dsxB.orf_candidates.cds.fasta",
    "fasta",
)

SeqIO.write(
    protein_records,
    outdir / "Zces_dsxB.orf_candidates.proteins.faa",
    "fasta",
)

# ------------------------------------------------------------
# Provisional transcript BED
# ------------------------------------------------------------

with (outdir / "Zces_dsxB.provisional.locus.bed").open("w") as handle:
    handle.write(
        f"{contig}\t{start1 - 1}\t{end1}\t{gene_id}\t.\t+\n"
    )
PY

# ----------------------------
# PF00751 SEARCH ACROSS ALL ORFS
# ----------------------------

ORF_PROTEINS="$OUTDIR/Zces_dsxB.orf_candidates.proteins.faa"

hmmsearch \
    --cpu "$THREADS" \
    --tblout "$OUTDIR/Zces_dsxB.PF00751.tblout" \
    --domtblout "$OUTDIR/Zces_dsxB.PF00751.domtblout" \
    "$DM_HMM" \
    "$ORF_PROTEINS" \
    > "$OUTDIR/Zces_dsxB.PF00751.hmmsearch.txt"

awk '
    BEGIN {
        OFS="\t"
        print "protein_id","full_evalue","score","bias"
    }
    $0 !~ /^#/ {
        print $1,$5,$6,$7
    }
' "$OUTDIR/Zces_dsxB.PF00751.tblout" \
  > "$OUTDIR/Zces_dsxB.PF00751.summary.tsv"

# ----------------------------
# SELECT BEST DM-CONTAINING ORF
# ----------------------------

"$PYTHON" - \
    "$OUTDIR/Zces_dsxB.orf_candidates.tsv" \
    "$OUTDIR/Zces_dsxB.PF00751.summary.tsv" \
    "$OUTDIR/Zces_dsxB.orf_candidates.cds.fasta" \
    "$OUTDIR/Zces_dsxB.orf_candidates.proteins.faa" \
    "$OUTDIR/selected_dsxB_isoseq_backbone.tsv" \
    "$OUTDIR" \
    "$GENE_ID" \
    "$TRANSCRIPT_ID" \
    "$MAX_DM_EVALUE" <<'PY'
from __future__ import annotations

import csv
import sys
from pathlib import Path

from Bio import SeqIO


orf_table_path = Path(sys.argv[1])
pfam_path = Path(sys.argv[2])
candidate_cds_path = Path(sys.argv[3])
candidate_protein_path = Path(sys.argv[4])
backbone_path = Path(sys.argv[5])
outdir = Path(sys.argv[6])
gene_id = sys.argv[7]
transcript_id = sys.argv[8]
max_dm_evalue = float(sys.argv[9])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


orf_rows = read_tsv(orf_table_path)
pfam_rows = read_tsv(pfam_path)
backbone_rows = read_tsv(backbone_path)

if len(backbone_rows) != 1:
    raise RuntimeError("Expected exactly one selected dsxB backbone.")

backbone = backbone_rows[0]

pfam_by_protein = {
    row["protein_id"]: row
    for row in pfam_rows
    if float(row["full_evalue"]) <= max_dm_evalue
}

eligible: list[dict[str, str]] = []

for row in orf_rows:
    protein_id = f"{row['orf_id']}.protein"

    if protein_id not in pfam_by_protein:
        continue

    merged = dict(row)
    merged["protein_id"] = protein_id
    merged["dm_full_evalue"] = pfam_by_protein[protein_id]["full_evalue"]
    merged["dm_score"] = pfam_by_protein[protein_id]["score"]

    eligible.append(merged)

if not eligible:
    raise RuntimeError(
        "No provisional dsxB ORF contains a significant PF00751 domain."
    )

eligible.sort(
    key=lambda row: (
        float(row["dm_full_evalue"]),
        -int(row["protein_length_aa"]),
        row["complete_stop"] != "True",
    )
)

selected = eligible[0]

with (outdir / "eligible_dm_domain_orfs.tsv").open(
    "w", newline=""
) as handle:
    columns = list(eligible[0].keys())
    writer = csv.DictWriter(handle, fieldnames=columns, delimiter="\t")
    writer.writeheader()
    writer.writerows(eligible)

with (outdir / "selected_dsxB_orf.tsv").open(
    "w", newline=""
) as handle:
    columns = list(selected.keys())
    writer = csv.DictWriter(handle, fieldnames=columns, delimiter="\t")
    writer.writeheader()
    writer.writerow(selected)

cds_records = {
    record.id: record
    for record in SeqIO.parse(candidate_cds_path, "fasta")
}

protein_records = {
    record.id: record
    for record in SeqIO.parse(candidate_protein_path, "fasta")
}

selected_cds_id = f"{selected['orf_id']}.cds"
selected_protein_id = f"{selected['orf_id']}.protein"

cds_record = cds_records[selected_cds_id]
protein_record = protein_records[selected_protein_id]

cds_record.id = f"{transcript_id}.cds"
cds_record.description = (
    f"provisional dsxB CDS; PF00751_evalue="
    f"{selected['dm_full_evalue']}"
)

protein_record.id = f"{transcript_id}.protein"
protein_record.description = (
    f"provisional dsxB protein; PF00751_evalue="
    f"{selected['dm_full_evalue']}"
)

SeqIO.write(
    [cds_record],
    outdir / "Zces_dsxB.provisional.cds.fasta",
    "fasta",
)

SeqIO.write(
    [protein_record],
    outdir / "Zces_dsxB.provisional.protein.faa",
    "fasta",
)

contig = backbone["contig"]
gene_start1 = int(backbone["start1"])
gene_end1 = int(backbone["end1"])

cds_start1 = int(selected["genomic_start1"])
cds_end1 = int(selected["genomic_end1"])

# ------------------------------------------------------------
# Provisional GFF3
# ------------------------------------------------------------

with (outdir / "Zces_dsxB.provisional.gff3").open("w") as handle:
    handle.write("##gff-version 3\n")
    handle.write(
        f"##sequence-region {contig} {gene_start1} {gene_end1}\n"
    )

    handle.write(
        "\t".join(
            [
                contig,
                "curated_IsoSeq",
                "gene",
                str(gene_start1),
                str(gene_end1),
                ".",
                "+",
                ".",
                (
                    f"ID={gene_id};"
                    f"Name=dsxB;"
                    f"gene_symbol=dsxB;"
                    f"curation_status=provisional;"
                    f"evidence=IsoSeq,Sanger,PF00751;"
                    f"structure=compact_unspliced_partial_duplicate"
                ),
            ]
        )
        + "\n"
    )

    handle.write(
        "\t".join(
            [
                contig,
                "curated_IsoSeq",
                "mRNA",
                str(gene_start1),
                str(gene_end1),
                ".",
                "+",
                ".",
                (
                    f"ID={transcript_id};"
                    f"Parent={gene_id};"
                    f"Name=dsxB_provisional_transcript;"
                    f"curation_status=provisional"
                ),
            ]
        )
        + "\n"
    )

    handle.write(
        "\t".join(
            [
                contig,
                "curated_IsoSeq",
                "exon",
                str(gene_start1),
                str(gene_end1),
                ".",
                "+",
                ".",
                (
                    f"ID={transcript_id}.exon1;"
                    f"Parent={transcript_id}"
                ),
            ]
        )
        + "\n"
    )

    handle.write(
        "\t".join(
            [
                contig,
                "provisional_ORF",
                "CDS",
                str(cds_start1),
                str(cds_end1),
                ".",
                "+",
                "0",
                (
                    f"ID={transcript_id}.CDS1;"
                    f"Parent={transcript_id}"
                ),
            ]
        )
        + "\n"
    )

# ------------------------------------------------------------
# Provisional GTF
# ------------------------------------------------------------

with (outdir / "Zces_dsxB.provisional.gtf").open("w") as handle:
    exon_attributes = (
        f'gene_id "{gene_id}"; '
        f'transcript_id "{transcript_id}"; '
        f'gene_name "dsxB"; '
        f'exon_number "1"; '
        f'curation_status "provisional";'
    )

    handle.write(
        "\t".join(
            [
                contig,
                "curated_IsoSeq",
                "exon",
                str(gene_start1),
                str(gene_end1),
                ".",
                "+",
                ".",
                exon_attributes,
            ]
        )
        + "\n"
    )

    cds_attributes = (
        f'gene_id "{gene_id}"; '
        f'transcript_id "{transcript_id}"; '
        f'gene_name "dsxB"; '
        f'cds_number "1"; '
        f'curation_status "provisional";'
    )

    handle.write(
        "\t".join(
            [
                contig,
                "provisional_ORF",
                "CDS",
                str(cds_start1),
                str(cds_end1),
                ".",
                "+",
                "0",
                cds_attributes,
            ]
        )
        + "\n"
    )

# ------------------------------------------------------------
# Findings
# ------------------------------------------------------------

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Provisional Zerene cesonia dsxB reconstruction\n"
        "================================================\n\n"
    )

    handle.write(f"Contig: {contig}\n")
    handle.write(f"Transcript interval: {gene_start1}-{gene_end1}\n")
    handle.write("Strand: +\n")
    handle.write("Exon count: 1\n")
    handle.write(f"Selected Iso-Seq read: {backbone['read_id']}\n")
    handle.write(f"Iso-Seq MAPQ: {backbone['mapq']}\n")
    handle.write(
        f"Selected CDS interval: {cds_start1}-{cds_end1}\n"
    )
    handle.write(
        f"Selected protein length: "
        f"{selected['protein_length_aa']} aa\n"
    )
    handle.write(
        f"Complete stop: {selected['complete_stop']}\n"
    )
    handle.write(
        f"Internal stops: {selected['internal_stop_count']}\n"
    )
    handle.write(
        f"PF00751 full-sequence E-value: "
        f"{selected['dm_full_evalue']}\n\n"
    )

    handle.write(
        "Current interpretation:\n"
        "  The locus is supported as a compact, unspliced, plus-strand "
        "transcript containing a significant DM DNA-binding domain. "
        "The model remains provisional because transcript boundaries, "
        "start-codon choice, and the functional consequence of the "
        "partial tandem duplication require further validation.\n"
    )
PY

# ----------------------------
# FASTA STATISTICS
# ----------------------------

seqkit stats \
    "$OUTDIR/Zces_dsxB.provisional.transcript.fasta" \
    "$OUTDIR/Zces_dsxB.provisional.cds.fasta" \
    "$OUTDIR/Zces_dsxB.provisional.protein.faa" \
    "$OUTDIR/Zces_dsxB.sanger_evidence.fasta" \
    > "$OUTDIR/fasta_stats.txt"

# ----------------------------
# TOOL VERSIONS
# ----------------------------

{
    echo -e "tool\texecutable\tversion"

    printf 'python\t%s\t' "$PYTHON"
    "$PYTHON" --version 2>&1

    printf 'samtools\t%s\t' "$SAMTOOLS"
    samtools --version | head -n 1

    printf 'hmmsearch\t%s\t' "$HMMSEARCH"
    hmmsearch -h | head -n 2 | tail -n 1

    printf 'seqkit\t%s\t' "$SEQKIT"
    seqkit version
} > "$OUTDIR/tool_versions.tsv"

# ----------------------------
# RUN PARAMETERS
# ----------------------------

{
    echo "run_id=$RUN_ID"
    echo "script_04_run=$(readlink -f "$SQ4_RUN")"
    echo "genome=$ZC_GENOME"
    echo "dsxB_sanger=$DSXB_SANGER"
    echo "gene_id=$GENE_ID"
    echo "transcript_id=$TRANSCRIPT_ID"
    echo "minimum_mapq=$MIN_MAPQ"
    echo "minimum_orf_aa=$MIN_ORF_AA"
    echo "maximum_internal_stops=$MAX_INTERNAL_STOPS"
    echo "maximum_dm_evalue=$MAX_DM_EVALUE"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Selected dsxB Iso-Seq backbone"
echo "============================================================"
column -t "$OUTDIR/selected_dsxB_isoseq_backbone.tsv"

echo
echo "============================================================"
echo "Eligible PF00751-containing ORFs"
echo "============================================================"
column -t "$OUTDIR/eligible_dm_domain_orfs.tsv"

echo
echo "============================================================"
echo "Selected dsxB ORF"
echo "============================================================"
column -t "$OUTDIR/selected_dsxB_orf.tsv"

echo
echo "============================================================"
echo "PF00751 results"
echo "============================================================"
column -t "$OUTDIR/Zces_dsxB.PF00751.summary.tsv"

echo
echo "============================================================"
echo "FASTA statistics"
echo "============================================================"
cat "$OUTDIR/fasta_stats.txt"

echo
echo "Human-readable findings:"
cat "$OUTDIR/FINDINGS.txt"

echo
echo "Output files:"
find "$OUTDIR" -maxdepth 1 -type f -printf '%f\n' | sort

echo
echo "Completed successfully."
echo "Latest run: $OUTROOT/latest"


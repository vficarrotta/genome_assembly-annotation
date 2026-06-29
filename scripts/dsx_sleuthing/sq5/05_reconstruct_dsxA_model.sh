#!/bin/bash
set -euo pipefail

# ============================================================
# 05_reconstruct_dsxA_model.sh
#
# Purpose:
#   Build a provisional Z. cesonia dsxA structural model from
#   the strongest recurrent plus-strand six-block Iso-Seq chain.
#
# This script:
#   - consumes frozen script 04 RNA evidence
#   - selects the highest-supported six-block dsxA exon chain
#   - records competing six-block chains
#   - extracts and concatenates genomic exon sequences
#   - identifies candidate ORFs in the spliced transcript
#   - translates the longest candidate ORF
#   - tests the protein for PF00751.23
#   - emits provisional GFF3/GTF/BED/FASTA outputs
#
# This script does NOT:
#   - overwrite BRAKER files
#   - claim final UTR boundaries
#   - merge the model into the genome-wide annotation
#   - resolve sex-specific alternative isoforms
# ============================================================

# ----------------------------
# FIXED INPUTS
# ----------------------------

SQ4_RUN="/scratch/vzf0010/gen_annot/dsx_sleuthing/04_rna_evidence/latest"

ZC_GENOME="/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta"

DM_HMM="/scratch/vzf0010/dsx_fasta_files/PF00751_DM_domain.hmm"

BM_DSX="/scratch/vzf0010/dsx_fasta_files/bm_dsx.faa"
HMEL_DSX="/scratch/vzf0010/dsx_fasta_files/Hmel1_dsx.faa"
CEU_DSX="/scratch/vzf0010/dsx_fasta_files/ceu_dsx_candidates.faa"
CCR_DSX="/scratch/vzf0010/dsx_fasta_files/ccr_dsx_candidates.faa"

OUTROOT="/scratch/vzf0010/gen_annot/dsx_sleuthing/05_reconstruct_dsxA"

PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

THREADS=8

GENE_ID="Zces_curated_dsxA"
TRANSCRIPT_ID="Zces_curated_dsxA.t1"

# Minimum Iso-Seq support for the selected chain.
MIN_CHAIN_SUPPORT=2

# Minimum translated ORF length retained in the ORF table.
MIN_ORF_AA=50

# ----------------------------
# RUN DIRECTORY
# ----------------------------

RUN_ID="$(date '+%Y%m%d_%H%M%S')"
OUTDIR="$OUTROOT/runs/$RUN_ID"
LOG="$OUTDIR/05_reconstruct_dsxA_model.log"

mkdir -p "$OUTDIR"
ln -sfn "$OUTDIR" "$OUTROOT/latest"

exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "05 — Reconstruct provisional Z. cesonia dsxA model"
echo "============================================================"
echo "Run ID:          $RUN_ID"
echo "Date:            $(date --iso-8601=seconds)"
echo "Host:            $(hostname)"
echo "Script 04 run:   $SQ4_RUN"
echo "Genome:          $ZC_GENOME"
echo "Gene ID:         $GENE_ID"
echo "Transcript ID:   $TRANSCRIPT_ID"
echo "Output:          $OUTDIR"
echo

# ----------------------------
# INPUT VALIDATION
# ----------------------------

required_files=(
    "$SQ4_RUN/STATUS.txt"
    "$SQ4_RUN/isoseq_exon_chain_support.tsv"
    "$SQ4_RUN/isoseq_exon_chains.tsv"
    "$SQ4_RUN/rna_splice_junction_support.tsv"
    "$SQ4_RUN/rna_depth_summary.tsv"
    "$ZC_GENOME"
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

if ! grep -q '^STATUS=FROZEN$' "$SQ4_RUN/STATUS.txt"; then
    echo "ERROR: script 04 latest run is not marked FROZEN." >&2
    exit 1
fi

if ! grep -q '^RESULT=PASS$' "$SQ4_RUN/STATUS.txt"; then
    echo "ERROR: script 04 latest run is not marked PASS." >&2
    exit 1
fi

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Python executable is unavailable: $PYTHON" >&2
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
        "isoseq_chain_support	$SQ4_RUN/isoseq_exon_chain_support.tsv" \
        "isoseq_chains	$SQ4_RUN/isoseq_exon_chains.tsv" \
        "junction_support	$SQ4_RUN/rna_splice_junction_support.tsv" \
        "genome	$ZC_GENOME" \
        "dm_hmm	$DM_HMM" \
        "bombyx_dsx	$BM_DSX" \
        "hmel_dsx	$HMEL_DSX" \
        "ceu_dsx	$CEU_DSX" \
        "ccr_dsx	$CCR_DSX"
    do
        role="${item%%$'\t'*}"
        path="${item#*$'\t'}"
        checksum="$(sha256sum "$path" | awk '{print $1}')"
        echo -e "${role}\t${path}\t${checksum}"
    done
} > "$OUTDIR/input_checksums.tsv"

cp "$SQ4_RUN/STATUS.txt" "$OUTDIR/04_STATUS.txt"

# ----------------------------
# SELECT CHAIN AND BUILD MODEL
# ----------------------------

"$PYTHON" - \
    "$SQ4_RUN/isoseq_exon_chain_support.tsv" \
    "$SQ4_RUN/isoseq_exon_chains.tsv" \
    "$SQ4_RUN/rna_splice_junction_support.tsv" \
    "$ZC_GENOME" \
    "$OUTDIR" \
    "$GENE_ID" \
    "$TRANSCRIPT_ID" \
    "$MIN_CHAIN_SUPPORT" \
    "$MIN_ORF_AA" <<'PY'
from __future__ import annotations

import csv
import subprocess
import sys
from collections import Counter
from pathlib import Path

from Bio.Seq import Seq
from Bio.SeqRecord import SeqRecord
from Bio import SeqIO


chain_support_path = Path(sys.argv[1])
chain_records_path = Path(sys.argv[2])
junction_support_path = Path(sys.argv[3])
genome_path = Path(sys.argv[4])
outdir = Path(sys.argv[5])
gene_id = sys.argv[6]
transcript_id = sys.argv[7]
min_chain_support = int(sys.argv[8])
min_orf_aa = int(sys.argv[9])


def read_tsv(path: Path) -> list[dict[str, str]]:
    with path.open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def parse_chain(text: str) -> list[tuple[int, int]]:
    blocks: list[tuple[int, int]] = []

    for item in text.split(","):
        start_text, end_text = item.split("-", 1)
        start = int(start_text)
        end = int(end_text)

        if start > end:
            raise ValueError(f"Invalid exon block: {item}")

        blocks.append((start, end))

    return blocks


chain_rows = read_tsv(chain_support_path)

eligible = [
    row
    for row in chain_rows
    if row["classification"] == "dsxA"
    and row["alignment_strand"] == "+"
    and int(row["block_count"]) == 6
    and int(row["supporting_alignments"]) >= min_chain_support
]

if not eligible:
    raise RuntimeError(
        "No plus-strand six-block dsxA chain met the minimum support threshold."
    )

# Prefer highest support. On ties, prefer the longest genomic extent,
# then the longest total spliced sequence.
def chain_rank(row: dict[str, str]) -> tuple[int, int, int]:
    blocks = parse_chain(row["exon_chain"])
    genomic_span = blocks[-1][1] - blocks[0][0] + 1
    spliced_length = sum(end - start + 1 for start, end in blocks)

    return (
        int(row["supporting_alignments"]),
        genomic_span,
        spliced_length,
    )


eligible.sort(key=chain_rank, reverse=True)
selected = eligible[0]
selected_blocks = parse_chain(selected["exon_chain"])

contig = selected["contig"]
strand = selected["alignment_strand"]
support_count = int(selected["supporting_alignments"])

if strand != "+":
    raise RuntimeError("Selected dsxA chain is not plus-strand.")

# Preserve all eligible competing models.
with (outdir / "eligible_six_block_dsxA_chains.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=chain_rows[0].keys(),
        delimiter="\t",
    )
    writer.writeheader()
    writer.writerows(eligible)

with (outdir / "selected_dsxA_chain.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.writer(handle, delimiter="\t")
    writer.writerow(
        [
            "gene_id",
            "transcript_id",
            "contig",
            "strand",
            "supporting_isoseq_alignments",
            "block_count",
            "exon_chain",
        ]
    )
    writer.writerow(
        [
            gene_id,
            transcript_id,
            contig,
            strand,
            support_count,
            len(selected_blocks),
            selected["exon_chain"],
        ]
    )

# ------------------------------------------------------------
# Fetch exon sequences using samtools faidx
# ------------------------------------------------------------

exon_records: list[SeqRecord] = []
spliced_parts: list[str] = []

for index, (start1, end1) in enumerate(selected_blocks, start=1):
    region = f"{contig}:{start1}-{end1}"

    result = subprocess.run(
        ["samtools", "faidx", str(genome_path), region],
        check=True,
        capture_output=True,
        text=True,
    )

    lines = result.stdout.strip().splitlines()

    if not lines or not lines[0].startswith(">"):
        raise RuntimeError(f"Failed to extract exon region: {region}")

    sequence = "".join(lines[1:]).upper()

    if len(sequence) != end1 - start1 + 1:
        raise RuntimeError(
            f"Unexpected sequence length for {region}: {len(sequence)}"
        )

    exon_record = SeqRecord(
        Seq(sequence),
        id=f"{transcript_id}.exon{index}",
        description=f"{region} strand=+",
    )
    exon_records.append(exon_record)
    spliced_parts.append(sequence)

SeqIO.write(
    exon_records,
    outdir / "Zces_dsxA.provisional.exons.fasta",
    "fasta",
)

transcript_sequence = "".join(spliced_parts)

transcript_record = SeqRecord(
    Seq(transcript_sequence),
    id=transcript_id,
    description=(
        f"provisional dsxA transcript; "
        f"{contig}:{selected_blocks[0][0]}-{selected_blocks[-1][1]}; "
        f"strand=+; IsoSeq_support={support_count}"
    ),
)

SeqIO.write(
    [transcript_record],
    outdir / "Zces_dsxA.provisional.transcript.fasta",
    "fasta",
)

# ------------------------------------------------------------
# ORF scan in the plus-strand spliced transcript
# ------------------------------------------------------------

stop_codons = {"TAA", "TAG", "TGA"}
orf_rows: list[dict[str, object]] = []

sequence = transcript_sequence

for frame in range(3):
    position = frame

    while position <= len(sequence) - 3:
        codon = sequence[position:position + 3]

        if codon != "ATG":
            position += 3
            continue

        stop_position = None

        for cursor in range(position + 3, len(sequence) - 2, 3):
            next_codon = sequence[cursor:cursor + 3]

            if next_codon in stop_codons:
                stop_position = cursor
                break

        if stop_position is None:
            cds_end0 = len(sequence) - ((len(sequence) - position) % 3)
            complete_stop = False
        else:
            cds_end0 = stop_position + 3
            complete_stop = True

        cds_sequence = sequence[position:cds_end0]
        protein = str(Seq(cds_sequence).translate(to_stop=False))

        if protein.endswith("*"):
            protein_without_terminal_stop = protein[:-1]
        else:
            protein_without_terminal_stop = protein

        if len(protein_without_terminal_stop) >= min_orf_aa:
            internal_stops = protein_without_terminal_stop.count("*")

            orf_rows.append(
                {
                    "orf_id": f"orf_{len(orf_rows) + 1}",
                    "frame": frame,
                    "transcript_start1": position + 1,
                    "transcript_end1": cds_end0,
                    "cds_length_nt": len(cds_sequence),
                    "protein_length_aa": len(protein_without_terminal_stop),
                    "complete_start": True,
                    "complete_stop": complete_stop,
                    "internal_stop_count": internal_stops,
                    "cds_sequence": cds_sequence,
                    "protein_sequence": protein_without_terminal_stop,
                }
            )

        position += 3

if not orf_rows:
    raise RuntimeError(
        f"No plus-strand ORF of at least {min_orf_aa} aa was found."
    )

orf_rows.sort(
    key=lambda row: (
        int(row["internal_stop_count"]) == 0,
        bool(row["complete_stop"]),
        int(row["protein_length_aa"]),
    ),
    reverse=True,
)

with (outdir / "Zces_dsxA.provisional.orf_candidates.tsv").open(
    "w", newline=""
) as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "orf_id",
            "frame",
            "transcript_start1",
            "transcript_end1",
            "cds_length_nt",
            "protein_length_aa",
            "complete_start",
            "complete_stop",
            "internal_stop_count",
        ],
        delimiter="\t",
        extrasaction="ignore",
    )
    writer.writeheader()
    writer.writerows(orf_rows)

selected_orf = orf_rows[0]

with (outdir / "selected_orf.tsv").open("w", newline="") as handle:
    writer = csv.DictWriter(
        handle,
        fieldnames=[
            "orf_id",
            "frame",
            "transcript_start1",
            "transcript_end1",
            "cds_length_nt",
            "protein_length_aa",
            "complete_start",
            "complete_stop",
            "internal_stop_count",
        ],
        delimiter="\t",
        extrasaction="ignore",
    )
    writer.writeheader()
    writer.writerow(selected_orf)

cds_record = SeqRecord(
    Seq(str(selected_orf["cds_sequence"])),
    id=f"{transcript_id}.cds",
    description=(
        f"provisional ORF; transcript_positions="
        f"{selected_orf['transcript_start1']}-"
        f"{selected_orf['transcript_end1']}"
    ),
)

protein_record = SeqRecord(
    Seq(str(selected_orf["protein_sequence"])),
    id=f"{transcript_id}.protein",
    description=(
        f"provisional translation; "
        f"length={selected_orf['protein_length_aa']} aa"
    ),
)

SeqIO.write(
    [cds_record],
    outdir / "Zces_dsxA.provisional.cds.fasta",
    "fasta",
)

SeqIO.write(
    [protein_record],
    outdir / "Zces_dsxA.provisional.protein.faa",
    "fasta",
)

# ------------------------------------------------------------
# Map transcript ORF positions back onto genomic exons
# ------------------------------------------------------------

orf_start0 = int(selected_orf["transcript_start1"]) - 1
orf_end0 = int(selected_orf["transcript_end1"])

transcript_cursor0 = 0
cds_segments: list[dict[str, int]] = []

for exon_index, (exon_start1, exon_end1) in enumerate(
    selected_blocks,
    start=1,
):
    exon_length = exon_end1 - exon_start1 + 1
    exon_tx_start0 = transcript_cursor0
    exon_tx_end0 = transcript_cursor0 + exon_length

    overlap_start0 = max(orf_start0, exon_tx_start0)
    overlap_end0 = min(orf_end0, exon_tx_end0)

    if overlap_start0 < overlap_end0:
        offset_start = overlap_start0 - exon_tx_start0
        offset_end = overlap_end0 - exon_tx_start0

        genomic_start1 = exon_start1 + offset_start
        genomic_end1 = exon_start1 + offset_end - 1

        cds_segments.append(
            {
                "exon_index": exon_index,
                "start1": genomic_start1,
                "end1": genomic_end1,
                "length": genomic_end1 - genomic_start1 + 1,
            }
        )

    transcript_cursor0 = exon_tx_end0

if not cds_segments:
    raise RuntimeError("Selected ORF did not map onto any genomic exon.")

# GFF3 phase on the plus strand.
translated_bases = 0

for segment in cds_segments:
    segment["phase"] = (3 - (translated_bases % 3)) % 3
    translated_bases += int(segment["length"])

gene_start1 = selected_blocks[0][0]
gene_end1 = selected_blocks[-1][1]

# ------------------------------------------------------------
# BED
# ------------------------------------------------------------

with (outdir / "Zces_dsxA.provisional.exons.bed").open("w") as handle:
    for index, (start1, end1) in enumerate(selected_blocks, start=1):
        handle.write(
            f"{contig}\t{start1 - 1}\t{end1}\t"
            f"{transcript_id}.exon{index}\t.\t+\n"
        )

with (outdir / "Zces_dsxA.provisional.locus.bed").open("w") as handle:
    handle.write(
        f"{contig}\t{gene_start1 - 1}\t{gene_end1}\t"
        f"{gene_id}\t.\t+\n"
    )

# ------------------------------------------------------------
# Provisional GFF3
# ------------------------------------------------------------

gff_path = outdir / "Zces_dsxA.provisional.gff3"

with gff_path.open("w") as handle:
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
                    f"Name=dsxA;"
                    f"gene_symbol=dsxA;"
                    f"curation_status=provisional;"
                    f"evidence=IsoSeq,Sanger,miniprot,STAR;"
                    f"IsoSeq_chain_support={support_count}"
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
                    f"Name=dsxA_provisional_transcript;"
                    f"curation_status=provisional"
                ),
            ]
        )
        + "\n"
    )

    for index, (start1, end1) in enumerate(selected_blocks, start=1):
        handle.write(
            "\t".join(
                [
                    contig,
                    "curated_IsoSeq",
                    "exon",
                    str(start1),
                    str(end1),
                    ".",
                    "+",
                    ".",
                    (
                        f"ID={transcript_id}.exon{index};"
                        f"Parent={transcript_id}"
                    ),
                ]
            )
            + "\n"
        )

    for index, segment in enumerate(cds_segments, start=1):
        handle.write(
            "\t".join(
                [
                    contig,
                    "provisional_ORF",
                    "CDS",
                    str(segment["start1"]),
                    str(segment["end1"]),
                    ".",
                    "+",
                    str(segment["phase"]),
                    (
                        f"ID={transcript_id}.CDS{index};"
                        f"Parent={transcript_id}"
                    ),
                ]
            )
            + "\n"
        )

# ------------------------------------------------------------
# Provisional GTF
# ------------------------------------------------------------

gtf_path = outdir / "Zces_dsxA.provisional.gtf"

with gtf_path.open("w") as handle:
    for index, (start1, end1) in enumerate(selected_blocks, start=1):
        attributes = (
            f'gene_id "{gene_id}"; '
            f'transcript_id "{transcript_id}"; '
            f'gene_name "dsxA"; '
            f'exon_number "{index}"; '
            f'curation_status "provisional";'
        )

        handle.write(
            "\t".join(
                [
                    contig,
                    "curated_IsoSeq",
                    "exon",
                    str(start1),
                    str(end1),
                    ".",
                    "+",
                    ".",
                    attributes,
                ]
            )
            + "\n"
        )

    for index, segment in enumerate(cds_segments, start=1):
        attributes = (
            f'gene_id "{gene_id}"; '
            f'transcript_id "{transcript_id}"; '
            f'gene_name "dsxA"; '
            f'cds_number "{index}"; '
            f'curation_status "provisional";'
        )

        handle.write(
            "\t".join(
                [
                    contig,
                    "provisional_ORF",
                    "CDS",
                    str(segment["start1"]),
                    str(segment["end1"]),
                    ".",
                    "+",
                    str(segment["phase"]),
                    attributes,
                ]
            )
            + "\n"
        )

# ------------------------------------------------------------
# Junction support corresponding to selected chain
# ------------------------------------------------------------

junction_rows = read_tsv(junction_support_path)
selected_junctions: list[tuple[int, int]] = []

for left, right in zip(selected_blocks[:-1], selected_blocks[1:]):
    selected_junctions.append((left[1] + 1, right[0] - 1))

support_lookup = {
    (
        int(row["intron_start1"]),
        int(row["intron_end1"]),
    ): row
    for row in junction_rows
}

with (outdir / "selected_dsxA_junction_support.tsv").open(
    "w", newline=""
) as handle:
    columns = [
        "intron_start1",
        "intron_end1",
        "star_support",
        "isoseq_support",
        "total_support",
        "xs_plus_support",
        "xs_minus_support",
    ]

    writer = csv.DictWriter(handle, fieldnames=columns, delimiter="\t")
    writer.writeheader()

    for intron_start1, intron_end1 in selected_junctions:
        source = support_lookup.get(
            (intron_start1, intron_end1),
            {},
        )

        writer.writerow(
            {
                "intron_start1": intron_start1,
                "intron_end1": intron_end1,
                "star_support": source.get("star_support", "0"),
                "isoseq_support": source.get("isoseq_support", "0"),
                "total_support": source.get("total_support", "0"),
                "xs_plus_support": source.get("xs_plus_support", "0"),
                "xs_minus_support": source.get("xs_minus_support", "0"),
            }
        )

# ------------------------------------------------------------
# Findings
# ------------------------------------------------------------

with (outdir / "FINDINGS.txt").open("w") as handle:
    handle.write(
        "Provisional Zerene cesonia dsxA reconstruction\n"
        "================================================\n\n"
    )

    handle.write(f"Contig: {contig}\n")
    handle.write(f"Gene interval: {gene_start1}-{gene_end1}\n")
    handle.write("Strand: +\n")
    handle.write(f"Exon count: {len(selected_blocks)}\n")
    handle.write(
        f"Selected Iso-Seq chain support: {support_count}\n"
    )
    handle.write(
        f"Spliced transcript length: {len(transcript_sequence)} nt\n"
    )
    handle.write(
        f"Selected provisional protein length: "
        f"{selected_orf['protein_length_aa']} aa\n"
    )
    handle.write(
        f"Selected ORF complete stop: "
        f"{selected_orf['complete_stop']}\n"
    )
    handle.write(
        f"Selected ORF internal stops: "
        f"{selected_orf['internal_stop_count']}\n\n"
    )

    handle.write(
        "Important limitation:\n"
        "  This is a provisional structural backbone selected from the "
        "most strongly recurrent six-block Iso-Seq chain. Terminal exon "
        "boundaries, UTRs, coding start, coding stop, and alternative "
        "sex-specific isoforms require further validation.\n"
    )
PY

# ----------------------------
# PF00751 VALIDATION
# ----------------------------

PROVISIONAL_PROTEIN="$OUTDIR/Zces_dsxA.provisional.protein.faa"

hmmsearch \
    --cpu "$THREADS" \
    --tblout "$OUTDIR/Zces_dsxA.PF00751.tblout" \
    --domtblout "$OUTDIR/Zces_dsxA.PF00751.domtblout" \
    "$DM_HMM" \
    "$PROVISIONAL_PROTEIN" \
    > "$OUTDIR/Zces_dsxA.PF00751.hmmsearch.txt"

awk '
    BEGIN {
        OFS="\t"
        print "protein_id","full_evalue","score","bias"
    }
    $0 !~ /^#/ {
        print $1,$5,$6,$7
    }
' "$OUTDIR/Zces_dsxA.PF00751.tblout" \
  > "$OUTDIR/Zces_dsxA.PF00751.summary.tsv"

# ----------------------------
# REFERENCE PROTEIN COMPARISON
# ----------------------------

cat \
    "$PROVISIONAL_PROTEIN" \
    "$BM_DSX" \
    "$HMEL_DSX" \
    "$CEU_DSX" \
    "$CCR_DSX" \
    > "$OUTDIR/Zces_dsxA_with_reference_dsx_proteins.faa"

seqkit stats \
    "$OUTDIR/Zces_dsxA.provisional.transcript.fasta" \
    "$OUTDIR/Zces_dsxA.provisional.cds.fasta" \
    "$OUTDIR/Zces_dsxA.provisional.protein.faa" \
    "$OUTDIR/Zces_dsxA_with_reference_dsx_proteins.faa" \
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
    echo "gene_id=$GENE_ID"
    echo "transcript_id=$TRANSCRIPT_ID"
    echo "minimum_chain_support=$MIN_CHAIN_SUPPORT"
    echo "minimum_orf_aa=$MIN_ORF_AA"
    echo "dm_hmm=$DM_HMM"
} > "$OUTDIR/run_parameters.txt"

# ----------------------------
# FINAL REPORT
# ----------------------------

echo
echo "============================================================"
echo "Selected dsxA Iso-Seq chain"
echo "============================================================"
column -t "$OUTDIR/selected_dsxA_chain.tsv"

echo
echo "============================================================"
echo "Selected junction support"
echo "============================================================"
column -t "$OUTDIR/selected_dsxA_junction_support.tsv"

echo
echo "============================================================"
echo "Selected ORF"
echo "============================================================"
column -t "$OUTDIR/selected_orf.tsv"

echo
echo "============================================================"
echo "PF00751 result"
echo "============================================================"
column -t "$OUTDIR/Zces_dsxA.PF00751.summary.tsv"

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


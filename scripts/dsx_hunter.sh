#!/bin/bash

set -euo pipefail

# ============================================================
# DSX hunting workflow
#
# Requirements:
#   - matched genome FASTA and GTF/GFF3
#   - Bombyx mori dsx protein query
#   - gffread
#   - DIAMOND
#   - SeqKit
#   - miniprot
#   - samtools
#
# Outputs:
#   - predicted proteins and CDS derived from annotation
#   - DIAMOND dsx candidate table
#   - top candidate protein FASTA
#   - matching annotation records
#   - independent miniprot genome mapping
#   - dsx genomic locus with flanking sequence
# ============================================================

# ----------------------------
# EDIT THESE VALUES
# ----------------------------

SPECIES_ID="ceu"

GENOME="/scratch/vzf0010/genomes/Ceu/Ceu_genome.fa"
ANNOTATION="/scratch/vzf0010/genomes/Ceu/Ceu_genomic.gff"

BM_DSX="/scratch/vzf0010/dsx_fasta_files/bm_dsx.faa"

OUTROOT="/scratch/vzf0010/dsx_hunting/${SPECIES_ID}"
DSX_COLLECTION="/scratch/vzf0010/dsx_fasta_files"

FLANK=20000
THREADS=8
TOP_N=10

# Local executable paths
# GFFREAD="/home/vzf0010/apps/gffread/gffread"
MINIPROT="/home/vzf0010/apps/miniprot/bin/miniprot"

module load gffreader
GFFREAD="$(command -v gffread)"

if [[ -z "$GFFREAD" || ! -x "$GFFREAD" ]]; then
    echo "ERROR: gffread was not exposed by gffreader/12.7" >&2
    exit 1
fi

# Functional-annotation Python environment for parsing
PYTHON="/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"

# ----------------------------
# INPUT VALIDATION
# ----------------------------

mkdir -p "$OUTROOT" "$DSX_COLLECTION"

for path in "$GENOME" "$ANNOTATION" "$BM_DSX"; do
    if [[ ! -s "$path" ]]; then
        echo "ERROR: required input missing or empty: $path" >&2
        exit 1
    fi
done

if [[ ! -x "$GFFREAD" ]]; then
    echo "ERROR: gffread executable not found: $GFFREAD" >&2
    exit 1
fi

if [[ ! -x "$MINIPROT" ]]; then
    echo "ERROR: miniprot executable not found: $MINIPROT" >&2
    exit 1
fi

echo "Species:    $SPECIES_ID"
echo "Genome:     $GENOME"
echo "Annotation: $ANNOTATION"
echo "Query:      $BM_DSX"
echo "Output:     $OUTROOT"

# ----------------------------
# 1. DERIVE PROTEINS AND CDS
# ----------------------------

RAW_PROTEINS="$OUTROOT/${SPECIES_ID}.annotation.proteins.raw.faa"
PROTEINS="$OUTROOT/${SPECIES_ID}.annotation.proteins.faa"
CDS="$OUTROOT/${SPECIES_ID}.annotation.cds.fna"

module purge
module load gffreader/12.7

GFFREAD="$(command -v gffread)"

if [[ -z "$GFFREAD" || ! -x "$GFFREAD" ]]; then
    echo "ERROR: gffread was not found after loading gffreader/12.7" >&2
    exit 1
fi

"$GFFREAD" \
    "$ANNOTATION" \
    -g "$GENOME" \
    -y "$RAW_PROTEINS" \
    -x "$CDS"

test -s "$RAW_PROTEINS"
test -s "$CDS"

DOT_COUNT=$(
    grep -v '^>' "$RAW_PROTEINS" \
    | tr -cd '.' \
    | wc -c
)

awk '
    /^>/ {
        print
        next
    }
    {
        gsub(/[[:space:]]/, "")
        gsub(/\./, "X")
        print toupper($0)
    }
' "$RAW_PROTEINS" > "$PROTEINS"

test -s "$PROTEINS"

printf 'species\tperiods_replaced_with_X\n%s\t%s\n' \
    "$SPECIES_ID" "$DOT_COUNT" \
    > "$OUTROOT/${SPECIES_ID}.protein_cleanup_qc.tsv"

echo "Replaced $DOT_COUNT period characters with X"

# ----------------------------
# 2. LOAD SEARCH UTILITIES
# ----------------------------

# module purge
module load diamond/2.0.5
module load seqkit/2.5.0

diamond version
seqkit version

# ----------------------------
# 3. BUILD DIAMOND DATABASE
# ----------------------------

DIAMOND_DB="$OUTROOT/${SPECIES_ID}.annotation.proteins"

diamond makedb \
    --in "$PROTEINS" \
    --db "$DIAMOND_DB"

# ----------------------------
# 4. SEARCH FOR DSX CANDIDATES
# ----------------------------

HITS="$OUTROOT/${SPECIES_ID}.bm_dsx_vs_proteins.tsv"

diamond blastp \
    --query "$BM_DSX" \
    --db "$DIAMOND_DB" \
    --out "$HITS" \
    --outfmt 6 \
        qseqid sseqid pident length mismatch gapopen \
        qstart qend sstart send evalue bitscore \
        qlen slen \
    --max-target-seqs 25 \
    --evalue 1e-5 \
    --threads "$THREADS"

if [[ ! -s "$HITS" ]]; then
    echo "WARNING: no DIAMOND protein hits were found." >&2
else
    awk 'BEGIN {
             OFS="\t";
             print "query","subject","pident","alignment_length",
                   "mismatch","gapopen","qstart","qend",
                   "sstart","send","evalue","bitscore",
                   "qlen","slen","qcov_pct","scov_pct"
         }
         {
             qcov = 100 * $4 / $13;
             scov = 100 * $4 / $14;
             print $0,qcov,scov
         }' "$HITS" \
      > "$OUTROOT/${SPECIES_ID}.bm_dsx_vs_proteins.with_coverage.tsv"

    cut -f2 "$HITS" \
      | awk '!seen[$0]++' \
      | head -n "$TOP_N" \
      > "$OUTROOT/${SPECIES_ID}.dsx_candidate_ids.txt"

    seqkit grep \
      -f "$OUTROOT/${SPECIES_ID}.dsx_candidate_ids.txt" \
      "$PROTEINS" \
      > "$OUTROOT/${SPECIES_ID}.dsx_candidates.faa"

    seqkit grep \
      -f "$OUTROOT/${SPECIES_ID}.dsx_candidate_ids.txt" \
      "$CDS" \
      > "$OUTROOT/${SPECIES_ID}.dsx_candidates.cds.fasta" \
      || true
fi

# ----------------------------
# 5. FIND CANDIDATES IN ANNOTATION
# ----------------------------

ANNOTATION_MATCHES="$OUTROOT/${SPECIES_ID}.dsx_candidate_annotation_records.tsv"
: > "$ANNOTATION_MATCHES"

if [[ -s "$OUTROOT/${SPECIES_ID}.dsx_candidate_ids.txt" ]]; then
    while read -r candidate_id; do
        [[ -z "$candidate_id" ]] && continue

        echo "### $candidate_id" >> "$ANNOTATION_MATCHES"

        # Search exact protein/transcript ID first.
        grep -F "$candidate_id" "$ANNOTATION" \
          >> "$ANNOTATION_MATCHES" || true

        # Also try stripping common protein suffixes such as -PA.
        base_id="${candidate_id%-P*}"
        if [[ "$base_id" != "$candidate_id" ]]; then
            grep -F "$base_id" "$ANNOTATION" \
              >> "$ANNOTATION_MATCHES" || true
        fi
    done < "$OUTROOT/${SPECIES_ID}.dsx_candidate_ids.txt"
fi

# ----------------------------
# 6. INDEPENDENT GENOME MAPPING
# ----------------------------

MINIPROT_GFF="$OUTROOT/${SPECIES_ID}.bm_dsx_miniprot.gff"

"$MINIPROT" \
    -t "$THREADS" \
    --gff \
    "$GENOME" \
    "$BM_DSX" \
    > "$MINIPROT_GFF"

test -s "$MINIPROT_GFF"

# ----------------------------
# 7. SELECT TOP MINIPROT LOCUS
# ----------------------------

TOP_LOCUS="$OUTROOT/${SPECIES_ID}.top_dsx_miniprot_locus.tsv"

awk 'BEGIN {OFS="\t"}
     $0 !~ /^#/ && ($3=="mRNA" || $3=="transcript") {
         print $1,$4,$5,$7,$9;
         exit
     }' "$MINIPROT_GFF" \
  > "$TOP_LOCUS"

if [[ ! -s "$TOP_LOCUS" ]]; then
    echo "ERROR: miniprot did not produce a recognizable mRNA/transcript record." >&2
    exit 1
fi

read -r CHR START END STRAND ATTRIBUTES < "$TOP_LOCUS"

echo "Top mapped locus:"
echo "  sequence: $CHR"
echo "  start:    $START"
echo "  end:      $END"
echo "  strand:   $STRAND"

# ----------------------------
# 8. EXTRACT LOCUS WITH FLANKS
# ----------------------------

REGION_START=$(( START > FLANK ? START - FLANK : 1 ))
REGION_END=$(( END + FLANK ))

module purge
module load gcc/4.8.5
module load samtools/1.20

samtools faidx "$GENOME"

# Cap the requested end coordinate at the contig/chromosome length.
SEQ_LENGTH=$(
    awk -v chr="$CHR" '$1==chr {print $2; exit}' "${GENOME}.fai"
)

if [[ -z "$SEQ_LENGTH" ]]; then
    echo "ERROR: miniprot sequence ID not found in FASTA index: $CHR" >&2
    exit 1
fi

if (( REGION_END > SEQ_LENGTH )); then
    REGION_END="$SEQ_LENGTH"
fi

LOCUS_FASTA="$OUTROOT/${SPECIES_ID}.dsx_plus${FLANK}bp.fasta"

samtools faidx \
    "$GENOME" \
    "${CHR}:${REGION_START}-${REGION_END}" \
    > "$LOCUS_FASTA"

test -s "$LOCUS_FASTA"

# ----------------------------
# 9. COPY PRIMARY CANDIDATES
# ----------------------------

if [[ -s "$OUTROOT/${SPECIES_ID}.dsx_candidates.faa" ]]; then
    cp -v \
      "$OUTROOT/${SPECIES_ID}.dsx_candidates.faa" \
      "$DSX_COLLECTION/${SPECIES_ID}_dsx_candidates.faa"
fi

if [[ -s "$OUTROOT/${SPECIES_ID}.dsx_candidates.cds.fasta" ]]; then
    cp -v \
      "$OUTROOT/${SPECIES_ID}.dsx_candidates.cds.fasta" \
      "$DSX_COLLECTION/${SPECIES_ID}_dsx_candidates.cds.fasta"
fi

cp -v \
  "$LOCUS_FASTA" \
  "$DSX_COLLECTION/${SPECIES_ID}_dsx_plus${FLANK}bp.fasta"

# ----------------------------
# 10. FINAL SUMMARY
# ----------------------------

echo
echo "===== DSX hunting complete ====="
echo "Species: $SPECIES_ID"
echo

if [[ -s "$HITS" ]]; then
    echo "Top DIAMOND hits:"
    column -t "$OUTROOT/${SPECIES_ID}.bm_dsx_vs_proteins.with_coverage.tsv" \
      | head -n 11
else
    echo "No annotation-derived DIAMOND candidates."
fi

echo
echo "Independent genome locus:"
cat "$TOP_LOCUS"

echo
echo "Output files:"
find "$OUTROOT" -maxdepth 1 -type f -printf '%f\n' | sort

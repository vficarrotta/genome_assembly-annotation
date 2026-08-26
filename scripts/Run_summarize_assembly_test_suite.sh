#!/bin/bash
#SBATCH --job-name=assembly_test_suite_summary
#SBATCH --output=assembly_test_suite_summary_%j.out
#SBATCH --error=assembly_test_suite_summary_%j.err
#SBATCH --time=02:00:00
#SBATCH --cpus-per-task=1
#SBATCH --mem=8G
#SBATCH --partition=general

set -euo pipefail

module load python/anaconda/3.11.4 || true

PROJECT_DIR="/scratch/vzf0010/gen_annot"
SUBMISSION_TSV="${PROJECT_DIR}/assembly_test_jobs_20260817_180603_plus_noalt.tsv"
OUTDIR="${PROJECT_DIR}/assembly_test_summary_20260817_180603_plus_noalt"
GENOME_ID="zc_ont_v1"

cd "$PROJECT_DIR"

python3 scripts/summarize_assembly_test_suite.py \
  --project-dir "$PROJECT_DIR" \
  --submission-tsv "$SUBMISSION_TSV" \
  --genome-id "$GENOME_ID" \
  --require-treatment flye_no_alt_contigs \
  --require-run-tag zc_ont_v1_flye_no_alt_20260821_150819 \
  --output-dir "$OUTDIR"

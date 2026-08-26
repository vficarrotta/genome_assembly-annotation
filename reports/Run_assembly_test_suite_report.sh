#!/bin/bash
#SBATCH --job-name=test_suite_report
#SBATCH --output=test_suite_report_%j.out
#SBATCH --error=test_suite_report_%j.err
#SBATCH --time=04:00:00
#SBATCH --cpus-per-task=1
#SBATCH --mem=16G
#SBATCH --partition=general

set -euo pipefail

module purge
module load gcc/9.3.0         || true
module load R/4.4.0.1

export PATH="/home/vzf0010/apps/pandoc-3.1.12.3/bin:$PATH"

module unload python/anaconda/3.11.4 2>/dev/null || true

unset CONDA_PREFIX
unset CONDA_DEFAULT_ENV
unset CONDA_SHLVL
unset PYTHONHOME
unset PYTHONPATH

PROJECT_DIR="/scratch/vzf0010/gen_annot"
cd "$PROJECT_DIR"

Rscript -e 'rmarkdown::render(
  input = "reports/assembly_test_suite_report.Rmd",
  output_format = "html_document",
  params = list(
    summary_dir = "/scratch/vzf0010/gen_annot/assembly_test_summary_20260817_180603_plus_noalt",
    submission_tsv = "/scratch/vzf0010/gen_annot/assembly_test_jobs_20260817_180603_plus_noalt.tsv",
    genome_id = "zc_ont_v1",
    report_title = "Zerene Assembly Benchmark Suite",
    standards_tsv = "/scratch/vzf0010/gen_annot/resources/assembly_quality_standards.tsv"
  )
)'

#!/usr/bin/env bash
#SBATCH --job-name=assembly_test_submit
#SBATCH --output=assembly_test_submit_%j.out
#SBATCH --error=assembly_test_submit_%j.err
#SBATCH --time=02:00:00
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=8G
#SBATCH --partition=general

set -Eeuo pipefail

PROJECT_DIR="${PROJECT_DIR:-/scratch/vzf0010/gen_annot}"
GENOME_ID="${GENOME_ID:-zc_ont_v1}"
STAMP="$(date +%Y%m%d_%H%M%S)"

cd "$PROJECT_DIR" || exit 1

echo "============================================================"
echo "Assembly test-suite submission"
echo "PROJECT_DIR=$PROJECT_DIR"
echo "GENOME_ID=$GENOME_ID"
echo "STAMP=$STAMP"
echo "SUBMIT_JOB_ID=${SLURM_JOB_ID:-local}"
echo "HOST=$(hostname)"
echo "============================================================"

# Basic preflight
git branch --show-current
git status --short
bash -n Run_nf_gen-annot.sh

if command -v nextflow >/dev/null 2>&1; then
    nextflow -version
else
    echo "WARNING: nextflow is not on PATH in the submission job."
    echo "The child launcher must load or resolve Nextflow itself."
fi

# Confirm configured executables/images before submission
grep -nE 'hifiasm_bin|hifiasm_extra_args|medaka_img|medaka_model|flye_bin|flye_no_alt_contigs' \
    nextflow.config || true

# Verify that the configured hifiasm parameter points to an executable.
HIFIASM_BIN="$(
    grep -E '^[[:space:]]*hifiasm_bin[[:space:]]*=' nextflow.config \
        | head -n1 \
        | sed -E 's/.*=[[:space:]]*["'\'']?([^"'\'']+)["'\'']?.*/\1/'
)"

if [[ -z "$HIFIASM_BIN" ]]; then
    echo "ERROR: Could not resolve params.hifiasm_bin from nextflow.config." >&2
    exit 1
fi

echo "Configured hifiasm: $HIFIASM_BIN"

if [[ ! -x "$HIFIASM_BIN" ]]; then
    echo "ERROR: Configured hifiasm is not executable: $HIFIASM_BIN" >&2
    exit 1
fi

"$HIFIASM_BIN" --version

# Submit lightweight READ_QC smoke test.
SMOKE_TAG="${GENOME_ID}_readqc_${STAMP}"

SMOKE_JOB="$(
    sbatch --parsable \
        --export=ALL,RUN_TAG="$SMOKE_TAG",ENTRY=READ_QC,ENTRY_GENOME_ID="$GENOME_ID" \
        Run_nf_gen-annot.sh
)"
SMOKE_JOB="${SMOKE_JOB%%;*}"

echo "READ_QC smoke job: $SMOKE_JOB"
echo "READ_QC run tag:   $SMOKE_TAG"

# Flye + purge_dups + Medaka, with hifiasm-ONT benchmark.
TAG_MEDAKA_HIFIASM="${GENOME_ID}_medaka_hifiasm_${STAMP}"

JOB_MEDAKA_HIFIASM="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_MEDAKA_HIFIASM",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",RUN_HIFIASM_ONT=true,POLISH_STRATEGY=medaka_only,MEDAKA_MODEL=auto \
        Run_nf_gen-annot.sh
)"
JOB_MEDAKA_HIFIASM="${JOB_MEDAKA_HIFIASM%%;*}"

echo "Medaka + hifiasm job: $JOB_MEDAKA_HIFIASM"
echo "Run tag:                $TAG_MEDAKA_HIFIASM"

# Flye + purge_dups + one Racon round + Medaka.
TAG_RACON1_MEDAKA="${GENOME_ID}_racon1_medaka_${STAMP}"

JOB_RACON1_MEDAKA="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_RACON1_MEDAKA",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",RUN_HIFIASM_ONT=false,POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=1,MEDAKA_MODEL=auto \
        Run_nf_gen-annot.sh
)"
JOB_RACON1_MEDAKA="${JOB_RACON1_MEDAKA%%;*}"

echo "Racon1 + Medaka job: $JOB_RACON1_MEDAKA"
echo "Run tag:             $TAG_RACON1_MEDAKA"

# Flye + purge_dups + two Racon rounds + Medaka.
TAG_RACON2_MEDAKA="${GENOME_ID}_racon2_medaka_${STAMP}"

JOB_RACON2_MEDAKA="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_RACON2_MEDAKA",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",RUN_HIFIASM_ONT=false,POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=2,MEDAKA_MODEL=auto \
        Run_nf_gen-annot.sh
)"
JOB_RACON2_MEDAKA="${JOB_RACON2_MEDAKA%%;*}"

echo "Racon2 + Medaka job: $JOB_RACON2_MEDAKA"
echo "Run tag:             $TAG_RACON2_MEDAKA"

# Flye + purge_dups + one Racon round only.
TAG_RACON_ONLY="${GENOME_ID}_racon1_only_${STAMP}"

JOB_RACON_ONLY="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_RACON_ONLY",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",RUN_HIFIASM_ONT=false,POLISH_STRATEGY=racon_only,RACON_ROUNDS=1 \
        Run_nf_gen-annot.sh
)"
JOB_RACON_ONLY="${JOB_RACON_ONLY%%;*}"

echo "Racon-only job: $JOB_RACON_ONLY"
echo "Run tag:        $TAG_RACON_ONLY"

# Flye + purge_dups with no polishing.
TAG_NO_POLISH="${GENOME_ID}_purged_unpolished_${STAMP}"

JOB_NO_POLISH="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_NO_POLISH",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",RUN_HIFIASM_ONT=false,POLISH_STRATEGY=none \
        Run_nf_gen-annot.sh
)"
JOB_NO_POLISH="${JOB_NO_POLISH%%;*}"

echo "Unpolished job: $JOB_NO_POLISH"
echo "Run tag:        $TAG_NO_POLISH"

# Flye --no-alt-contigs + purge_dups with no polishing.
TAG_FLYE_NO_ALT="${GENOME_ID}_flye_no_alt_${STAMP}"

JOB_FLYE_NO_ALT="$(
    sbatch --parsable \
        --dependency=afterok:"$SMOKE_JOB" \
        --export=ALL,RUN_TAG="$TAG_FLYE_NO_ALT",CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID="$GENOME_ID",FLYE_NO_ALT_CONTIGS=true,RUN_HIFIASM_ONT=false,POLISH_STRATEGY=none \
        Run_nf_gen-annot.sh
)"
JOB_FLYE_NO_ALT="${JOB_FLYE_NO_ALT%%;*}"

echo "Flye no-alt-contigs job: $JOB_FLYE_NO_ALT"
echo "Run tag:                 $TAG_FLYE_NO_ALT"

# Save submission mapping.
SUBMISSION_FILE="assembly_test_jobs_${STAMP}.tsv"

{
    printf "treatment\trun_tag\tjob_id\n"
    printf "read_qc_smoke\t%s\t%s\n" \
        "$SMOKE_TAG" "$SMOKE_JOB"
    printf "medaka_only_plus_hifiasm\t%s\t%s\n" \
        "$TAG_MEDAKA_HIFIASM" "$JOB_MEDAKA_HIFIASM"
    printf "racon1_medaka\t%s\t%s\n" \
        "$TAG_RACON1_MEDAKA" "$JOB_RACON1_MEDAKA"
    printf "racon2_medaka\t%s\t%s\n" \
        "$TAG_RACON2_MEDAKA" "$JOB_RACON2_MEDAKA"
    printf "racon1_only\t%s\t%s\n" \
        "$TAG_RACON_ONLY" "$JOB_RACON_ONLY"
    printf "purged_unpolished\t%s\t%s\n" \
        "$TAG_NO_POLISH" "$JOB_NO_POLISH"
    printf "flye_no_alt_contigs\t%s\t%s\n" \
        "$TAG_FLYE_NO_ALT" "$JOB_FLYE_NO_ALT"
} | tee "$SUBMISSION_FILE"

cat <<SUMMARY

Submission complete.

Mapping file:
  $PROJECT_DIR/$SUBMISSION_FILE

Monitor:
  squeue -u "$USER" -o "%.18i %.12P %.38j %.10T %.12M %.5D %R"

Accounting:
  sacct -j "$SMOKE_JOB,$JOB_MEDAKA_HIFIASM,$JOB_RACON1_MEDAKA,$JOB_RACON2_MEDAKA,$JOB_RACON_ONLY,$JOB_NO_POLISH,$JOB_FLYE_NO_ALT" --format=JobID,JobName%40,State,Elapsed,MaxRSS,ExitCode

SUMMARY

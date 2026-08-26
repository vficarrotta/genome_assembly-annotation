#!/bin/bash
#SBATCH --time=5-00:00:00
#SBATCH --job-name=nf-gen-annot
#SBATCH --error=%j_nf-gen-annot_err
#SBATCH --output=%j_nf-gen-annot_out
#SBATCH --partition=general
#SBATCH -n1
#SBATCH -N1
#SBATCH --mail-type=ALL
#SBATCH --mem=32G
#SBATCH --no-requeue

set -euo pipefail

source ~/.bash_profile >/dev/null 2>&1 || true

export NXF_ANSI_LOG=false
export NXF_FILE_CREATION_MODE=0755
# export NXF_DEBUG=2

# Optional high-level overrides only.
# Leave unset to use nextflow.config defaults.
MODE="${MODE:-full}"
ENTRY="${ENTRY:-FULL}"
RESUME="${RESUME:-false}"
CONCURRENT_RUN="${CONCURRENT_RUN:-false}"
RESUME_SESSION_ID="${RESUME_SESSION_ID:-}"

PROJECT_DIR="${PROJECT_DIR:-/scratch/vzf0010/gen_annot}"
PROJECT_DIR="$(readlink -f "$PROJECT_DIR")"
cd "$PROJECT_DIR"

export NXF_HOME="${NXF_HOME:-/scratch/vzf0010/.nextflow}"
NXF_HOME="$(readlink -m "$NXF_HOME")"
export NXF_HOME

# Fresh runs get a new RUN_TAG by default. Concurrent parameterized runs should
# set CONCURRENT_RUN=true and must provide RUN_TAG explicitly.
if [[ "${CONCURRENT_RUN}" == "true" && -z "${RUN_TAG:-}" ]]; then
  echo "ERROR: CONCURRENT_RUN=true requires explicit RUN_TAG" >&2
  exit 2
fi

if [[ "${RESUME}" == "true" ]]; then
  : "${RUN_TAG:?RESUME=true requires RUN_TAG to be set to the original run tag}"
else
  RUN_TAG="${RUN_TAG:-$(date +%Y%m%d_%H%M%S)_${SLURM_JOB_ID:-local}}"
fi

RUN_ROOT="${PROJECT_DIR}/runs/${RUN_TAG}"
RUN_LOG_DIR="${RUN_ROOT}/logs"

if [[ -e "$RUN_ROOT" && "$RESUME" != "true" ]]; then
  echo "ERROR: run directory already exists: $RUN_ROOT; set RESUME=true to reuse RUN_TAG=$RUN_TAG" >&2
  exit 2
fi
if [[ "$RESUME" == "true" ]]; then
    if [[ -n "$RESUME_SESSION_ID" ]]; then
        NF_CMD+=( -resume "$RESUME_SESSION_ID" )
    else
        NF_CMD+=( -resume )
    fi
fi
# if [[ "$RESUME" == "true" && ! -d "$RUN_ROOT" ]]; then
#   echo "ERROR: RESUME=true requested but run directory does not exist: $RUN_ROOT" >&2
#   exit 2
# fi

export NXF_WORK="${RUN_ROOT}/work"
export NXF_TEMP="${NXF_TEMP:-${RUN_ROOT}/tmp}"

NXF_WORK="$(readlink -m "$NXF_WORK")"
NXF_TEMP="$(readlink -m "$NXF_TEMP")"
RUN_ROOT="$(readlink -m "$RUN_ROOT")"
RUN_LOG_DIR="$(readlink -m "$RUN_LOG_DIR")"
export NXF_CACHE_DIR="${NXF_CACHE_DIR:-${RUN_ROOT}/.nextflow}"
NXF_CACHE_DIR="$(readlink -m "$NXF_CACHE_DIR")"
CONTROLLER_LOCK_DIR="${RUN_ROOT}/controller.lock"
CONTROLLER_LOCK_DIR="$(readlink -m "$CONTROLLER_LOCK_DIR")"

export NXF_WORK
export NXF_TEMP
export NXF_CACHE_DIR
mkdir -p "$NXF_HOME" "$RUN_ROOT" "$NXF_WORK" "$NXF_TEMP" "$NXF_CACHE_DIR" "$RUN_LOG_DIR"

if ! mkdir "$CONTROLLER_LOCK_DIR" 2>/dev/null; then
  echo "ERROR: another launcher is already using RUN_TAG=$RUN_TAG" >&2
  echo "ERROR: controller lock exists: $CONTROLLER_LOCK_DIR" >&2
  exit 2
fi
trap 'rm -f "$CONTROLLER_LOCK_DIR/owner.tsv" 2>/dev/null || true; rmdir "$CONTROLLER_LOCK_DIR" 2>/dev/null || true' EXIT
{
  printf 'field\tvalue\n'
  printf 'run_tag\t%s\n' "$RUN_TAG"
  printf 'pid\t%s\n' "$$"
  printf 'hostname\t%s\n' "$(hostname)"
  printf 'slurm_job_id\t%s\n' "${SLURM_JOB_ID:-local}"
  printf 'timestamp\t%s\n' "$(date -Is)"
  printf 'nxf_cache_dir\t%s\n' "$NXF_CACHE_DIR"
  printf 'nxf_work\t%s\n' "$NXF_WORK"
} > "$CONTROLLER_LOCK_DIR/owner.tsv"

SLURM_ID="${SLURM_JOB_ID:-local}"
STDOUT_LOG="${RUN_LOG_DIR}/${RUN_TAG}_${SLURM_ID}.stdout.log"
STDERR_LOG="${RUN_LOG_DIR}/${RUN_TAG}_${SLURM_ID}.stderr.log"
export NXF_LOG_FILE="${RUN_LOG_DIR}/.nextflow.log"
exec > >(tee -a "$STDOUT_LOG")
exec 2> >(tee -a "$STDERR_LOG" >&2)

# General temp vars for tools that do not honor NXF_TEMP directly.
export TMPDIR="$NXF_TEMP"
export TEMP="$NXF_TEMP"
export TMP="$NXF_TEMP"

NF_BIN="${NF_BIN:-/home/vzf0010/apps/nextflow/nextflow}"
MAIN_NF="${MAIN_NF:-main.nf}"
CONFIG="${CONFIG:-nextflow.config}"
PROFILE="${PROFILE:-slurm}"

RUN_READ_QC="${RUN_READ_QC:-}"
RUN_ASSEMBLY="${RUN_ASSEMBLY:-}"
RUN_PURGE_DUPS="${RUN_PURGE_DUPS:-}"
RUN_POLISH="${RUN_POLISH:-}"
RUN_QC="${RUN_QC:-}"
RUN_REPEAT="${RUN_REPEAT:-}"
RUN_ANNOTATION="${RUN_ANNOTATION:-}"
RUN_MULTIQC="${RUN_MULTIQC:-}"

# Functional annotation toggles introduced in functional Phase 1 main.nf/config.
RUN_FUNCTIONAL_ANNOTATION="${RUN_FUNCTIONAL_ANNOTATION:-}"
RUN_FUNCTIONAL_PHASE1="${RUN_FUNCTIONAL_PHASE1:-}"
RUN_FUNCTIONAL_EGGNOG="${RUN_FUNCTIONAL_EGGNOG:-}"
RUN_FUNCTIONAL_PHASE2_SUMMARY="${RUN_FUNCTIONAL_PHASE2_SUMMARY:-}"
RUN_FUNCTIONAL_PHASE3_SUMMARY="${RUN_FUNCTIONAL_PHASE3_SUMMARY:-}"

# Annotation sub-branch toggles introduced in annotation_pass2 main.nf/config.
RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-}"
RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-}"
RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-}"
RUN_BRAKER3="${RUN_BRAKER3:-}"
RUN_PASA="${RUN_PASA:-}"
RUN_HIFIASM_ONT="${RUN_HIFIASM_ONT:-}"
HIFIASM_BIN="${HIFIASM_BIN:-}"
HIFIASM_EXTRA_ARGS="${HIFIASM_EXTRA_ARGS:-}"
FLYE_NO_ALT_CONTIGS="${FLYE_NO_ALT_CONTIGS:-false}"

# Optional manifest/path overrides. Leave empty to use nextflow.config defaults.
GENOMESHEET="${GENOMESHEET:-}"
ANNOTATIONSHEET="${ANNOTATIONSHEET:-}"
FUNCTIONAL_ANNOTATIONSHEET="${FUNCTIONAL_ANNOTATIONSHEET:-}"
OUTDIR="${OUTDIR:-}"
ENTRY_GENOME_FASTA="${ENTRY_GENOME_FASTA:-}"
ENTRY_GENOME_ID="${ENTRY_GENOME_ID:-}"
ENTRY_SPECIES="${ENTRY_SPECIES:-}"
ENTRY_GENOME_SIZE="${ENTRY_GENOME_SIZE:-}"
ENTRY_SEX="${ENTRY_SEX:-}"
ENTRY_RUN_TAG="${ENTRY_RUN_TAG:-}"
ENTRY_ASSEMBLY_STAGE="${ENTRY_ASSEMBLY_STAGE:-}"
ENTRY_REPEAT_STAGE="${ENTRY_REPEAT_STAGE:-}"
ENTRY_ANNOTATION_STAGE="${ENTRY_ANNOTATION_STAGE:-}"
ENTRY_ASSEMBLY_MANIFEST="${ENTRY_ASSEMBLY_MANIFEST:-}"
ENTRY_REPEAT_MANIFEST="${ENTRY_REPEAT_MANIFEST:-}"
ENTRY_STRUCTURAL_MANIFEST="${ENTRY_STRUCTURAL_MANIFEST:-}"
ENTRY_GFF3="${ENTRY_GFF3:-}"
ENTRY_GTF="${ENTRY_GTF:-}"
ENTRY_PROTEIN_FASTA="${ENTRY_PROTEIN_FASTA:-}"
ENTRY_CDS_FASTA="${ENTRY_CDS_FASTA:-}"

BUSCO_LINEAGE="${BUSCO_LINEAGE:-}"
POLISH_STRATEGY="${POLISH_STRATEGY:-}"
RACON_ROUNDS="${RACON_ROUNDS:-}"
MEDAKA_MODEL="${MEDAKA_MODEL:-}"
MEDAKA_IMG="${MEDAKA_IMG:-}"
ANNOTATION_MODE="${ANNOTATION_MODE:-}"
PROTEIN_DB_FAA="${PROTEIN_DB_FAA:-}"
MINIPROT_BIN="${MINIPROT_BIN:-}"
BRAKER_USE_CONTAINER="${BRAKER_USE_CONTAINER:-}"
BRAKER_IMG="${BRAKER_IMG:-}"
AUGUSTUS_CONFIG_SRC="${AUGUSTUS_CONFIG_SRC:-}"

# Optional functional Phase 1 tool/config overrides.
FUNCTIONAL_PYTHON="${FUNCTIONAL_PYTHON:-}"
FUNCTIONAL_SEQKIT_BIN="${FUNCTIONAL_SEQKIT_BIN:-}"
FUNCTIONAL_FAIL_ON_MISSING="${FUNCTIONAL_FAIL_ON_MISSING:-}"
FUNCTIONAL_SPECIES_INCLUDE="${FUNCTIONAL_SPECIES_INCLUDE:-}"
FUNCTIONAL_EGGNOG_ENV="${FUNCTIONAL_EGGNOG_ENV:-}"
FUNCTIONAL_EGGNOG_BIN="${FUNCTIONAL_EGGNOG_BIN:-}"
FUNCTIONAL_EGGNOG_DATA_DIR="${FUNCTIONAL_EGGNOG_DATA_DIR:-}"
FUNCTIONAL_EGGNOG_DMND_DB="${FUNCTIONAL_EGGNOG_DMND_DB:-}"
FUNCTIONAL_EGGNOG_EXTRA_ARGS="${FUNCTIONAL_EGGNOG_EXTRA_ARGS:-}"
FUNCTIONAL_EGGNOG_SUBSET_IDS="${FUNCTIONAL_EGGNOG_SUBSET_IDS:-}"
FUNCTIONAL_DSX_IDS="${FUNCTIONAL_DSX_IDS:-}"
FUNCTIONAL_REQUIRE_DSX_PROPAGATION="${FUNCTIONAL_REQUIRE_DSX_PROPAGATION:-}"
FUNCTIONAL_PHASE3_SPECIES="${FUNCTIONAL_PHASE3_SPECIES:-}"
FUNCTIONAL_PHASE3_EGGNOG_SUMMARY="${FUNCTIONAL_PHASE3_EGGNOG_SUMMARY:-}"
FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS="${FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS:-}"
FUNCTIONAL_PHASE3_DSX_AUDIT="${FUNCTIONAL_PHASE3_DSX_AUDIT:-}"
FUNCTIONAL_PHASE3_PHASE2_SUMMARY="${FUNCTIONAL_PHASE3_PHASE2_SUMMARY:-}"
FUNCTIONAL_PHASE3_PHASE1_SUMMARY="${FUNCTIONAL_PHASE3_PHASE1_SUMMARY:-}"
FUNCTIONAL_PHASE3_REQUIRE_EXISTING="${FUNCTIONAL_PHASE3_REQUIRE_EXISTING:-}"

WITH_DAG="${WITH_DAG:-}"

POLISH_STRATEGY_SUPPLIED="${POLISH_STRATEGY:-<config default>}"
POLISH_STRATEGY_EFFECTIVE="${POLISH_STRATEGY:-racon_medaka}"
case "$POLISH_STRATEGY_EFFECTIVE" in
  racon_medaka|medaka_only|racon_only|none)
    ;;
  medaka)
    POLISH_STRATEGY_EFFECTIVE="medaka_only"
    ;;
  racon)
    POLISH_STRATEGY_EFFECTIVE="racon_only"
    ;;
  dorado)
    echo "ERROR: POLISH_STRATEGY=dorado is reserved but is not implemented yet. Dorado polish will be added in Patch 4." >&2
    exit 2
    ;;
  *)
    echo "ERROR: invalid POLISH_STRATEGY=${POLISH_STRATEGY_EFFECTIVE}" >&2
    echo "ERROR: Current supported strategies: racon_medaka, medaka_only, racon_only, none, medaka, racon" >&2
    echo "ERROR: Reserved but not yet runnable: dorado" >&2
    exit 2
    ;;
esac

case "$ENTRY" in
  FULL|READ_QC|ASSEMBLY|ASSEMBLY_QC|REPEAT_ANNOTATION|STRUCTURAL_ANNOTATION|FUNCTIONAL_ANNOTATION)
    ;;
  *)
    echo "ERROR: ENTRY must be one of: FULL | READ_QC | ASSEMBLY | ASSEMBLY_QC | REPEAT_ANNOTATION | STRUCTURAL_ANNOTATION | FUNCTIONAL_ANNOTATION" >&2
    exit 2
    ;;
esac

case "$MODE" in
  full)
    ;;
  assembly_only)
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    ;;
  build_no_repeat)
    RUN_REPEAT="${RUN_REPEAT:-false}"
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    ;;
  genome_build_only)
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    ;;
  annotation_prep)
    # Evidence-prep pass for the new annotation leg.
    # IMPORTANT: current main.nf still requires run_assembly=true, so use this with
    # RESUME=true,RUN_TAG=<completed build run tag> to reuse completed assembly/repeat outputs.
    RUN_ANNOTATION="${RUN_ANNOTATION:-true}"
    RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-true}"
    RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-true}"
    RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-true}"
    RUN_BRAKER3="${RUN_BRAKER3:-false}"
    RUN_PASA="${RUN_PASA:-false}"
    ;;
  annotation_braker)
    # Same as annotation_prep, but opts into BRAKER. Use only after braker.pl smoke test.
    RUN_ANNOTATION="${RUN_ANNOTATION:-true}"
    RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-true}"
    RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-true}"
    RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-true}"
    RUN_BRAKER3="${RUN_BRAKER3:-true}"
    RUN_PASA="${RUN_PASA:-false}"
    ;;
  functional_phase1)
    # Functional annotation Phase 1 smoke test.
    # This mode intentionally disables genome-build branches and runs only:
    #   FUNCTIONAL_MANIFEST_AUDIT
    #   FUNCTIONAL_FASTA_STATS
    #   FUNCTIONAL_PHASE1_SUMMARY
    RUN_READ_QC="${RUN_READ_QC:-false}"
    RUN_ASSEMBLY="${RUN_ASSEMBLY:-false}"
    RUN_PURGE_DUPS="${RUN_PURGE_DUPS:-false}"
    RUN_POLISH="${RUN_POLISH:-false}"
    RUN_QC="${RUN_QC:-false}"
    RUN_REPEAT="${RUN_REPEAT:-false}"
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    RUN_MULTIQC="${RUN_MULTIQC:-false}"

    RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-false}"
    RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-false}"
    RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-false}"
    RUN_BRAKER3="${RUN_BRAKER3:-false}"
    RUN_PASA="${RUN_PASA:-false}"
    RUN_HIFIASM_ONT="${RUN_HIFIASM_ONT:-false}"

    RUN_FUNCTIONAL_ANNOTATION="${RUN_FUNCTIONAL_ANNOTATION:-true}"
    RUN_FUNCTIONAL_PHASE1="${RUN_FUNCTIONAL_PHASE1:-true}"
    ;;
  functional_phase2_eggnog)
    # Functional annotation Phase 2 EggNOG test.
    # This mode intentionally disables genome-build branches and runs only the
    # functional manifest/FASTA smoke test plus EggNOG on selected manifest species.
    # Scope is controlled by FUNCTIONAL_SPECIES_INCLUDE or the functional manifest.
    RUN_READ_QC="${RUN_READ_QC:-false}"
    RUN_ASSEMBLY="${RUN_ASSEMBLY:-false}"
    RUN_PURGE_DUPS="${RUN_PURGE_DUPS:-false}"
    RUN_POLISH="${RUN_POLISH:-false}"
    RUN_QC="${RUN_QC:-false}"
    RUN_REPEAT="${RUN_REPEAT:-false}"
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    RUN_MULTIQC="${RUN_MULTIQC:-false}"

    RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-false}"
    RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-false}"
    RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-false}"
    RUN_BRAKER3="${RUN_BRAKER3:-false}"
    RUN_PASA="${RUN_PASA:-false}"
    RUN_HIFIASM_ONT="${RUN_HIFIASM_ONT:-false}"

    RUN_FUNCTIONAL_ANNOTATION="${RUN_FUNCTIONAL_ANNOTATION:-true}"
    RUN_FUNCTIONAL_PHASE1="${RUN_FUNCTIONAL_PHASE1:-true}"
    RUN_FUNCTIONAL_EGGNOG="${RUN_FUNCTIONAL_EGGNOG:-true}"
    RUN_FUNCTIONAL_PHASE2_SUMMARY="${RUN_FUNCTIONAL_PHASE2_SUMMARY:-true}"
    FUNCTIONAL_SPECIES_INCLUDE="${FUNCTIONAL_SPECIES_INCLUDE:-}"
    ;;
  functional_phase3_summary)
    # Functional annotation Phase 3 final reporting layer.
    # This mode intentionally disables genome-build and EggNOG execution branches.
    # It consumes existing Phase 1/2 outputs and writes cleaned/report-ready tables.
    RUN_READ_QC="${RUN_READ_QC:-false}"
    RUN_ASSEMBLY="${RUN_ASSEMBLY:-false}"
    RUN_PURGE_DUPS="${RUN_PURGE_DUPS:-false}"
    RUN_POLISH="${RUN_POLISH:-false}"
    RUN_QC="${RUN_QC:-false}"
    RUN_REPEAT="${RUN_REPEAT:-false}"
    RUN_ANNOTATION="${RUN_ANNOTATION:-false}"
    RUN_MULTIQC="${RUN_MULTIQC:-false}"

    RUN_ISOSEQ_EVIDENCE="${RUN_ISOSEQ_EVIDENCE:-false}"
    RUN_RNASEQ_EVIDENCE="${RUN_RNASEQ_EVIDENCE:-false}"
    RUN_PROTEIN_EVIDENCE="${RUN_PROTEIN_EVIDENCE:-false}"
    RUN_BRAKER3="${RUN_BRAKER3:-false}"
    RUN_PASA="${RUN_PASA:-false}"
    RUN_HIFIASM_ONT="${RUN_HIFIASM_ONT:-false}"

    RUN_FUNCTIONAL_ANNOTATION="${RUN_FUNCTIONAL_ANNOTATION:-true}"
    RUN_FUNCTIONAL_PHASE1="${RUN_FUNCTIONAL_PHASE1:-false}"
    RUN_FUNCTIONAL_EGGNOG="${RUN_FUNCTIONAL_EGGNOG:-false}"
    RUN_FUNCTIONAL_PHASE2_SUMMARY="${RUN_FUNCTIONAL_PHASE2_SUMMARY:-false}"
    RUN_FUNCTIONAL_PHASE3_SUMMARY="${RUN_FUNCTIONAL_PHASE3_SUMMARY:-true}"
    FUNCTIONAL_SPECIES_INCLUDE="${FUNCTIONAL_SPECIES_INCLUDE:-}"
    FUNCTIONAL_PHASE3_SPECIES="${FUNCTIONAL_PHASE3_SPECIES:-}"
    ;;
  *)
    echo "ERROR: MODE must be one of: full | assembly_only | build_no_repeat | genome_build_only | annotation_prep | annotation_braker | functional_phase1 | functional_phase2_eggnog | functional_phase3_summary" >&2
    exit 2
    ;;
esac

if [[ ! -x "$NF_BIN" ]]; then
  echo "ERROR: NF_BIN not found or not executable: $NF_BIN" >&2
  exit 2
fi
if [[ ! -s "$MAIN_NF" ]]; then
  echo "ERROR: MAIN_NF not found or empty: $MAIN_NF" >&2
  exit 2
fi
if [[ -n "$CONFIG" && ! -s "$CONFIG" ]]; then
  echo "ERROR: CONFIG not found or empty: $CONFIG" >&2
  exit 2
fi
if [[ -n "$GENOMESHEET" && ! -s "$GENOMESHEET" ]]; then
  echo "ERROR: GENOMESHEET not found or empty: $GENOMESHEET" >&2
  exit 2
fi
if [[ -n "$ANNOTATIONSHEET" && ! -s "$ANNOTATIONSHEET" ]]; then
  echo "ERROR: ANNOTATIONSHEET not found or empty: $ANNOTATIONSHEET" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_ANNOTATIONSHEET" && ! -s "$FUNCTIONAL_ANNOTATIONSHEET" ]]; then
  echo "ERROR: FUNCTIONAL_ANNOTATIONSHEET not found or empty: $FUNCTIONAL_ANNOTATIONSHEET" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PYTHON" && ! -x "$FUNCTIONAL_PYTHON" ]]; then
  echo "ERROR: FUNCTIONAL_PYTHON not found or not executable: $FUNCTIONAL_PYTHON" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_SEQKIT_BIN" && ! -x "$FUNCTIONAL_SEQKIT_BIN" ]]; then
  echo "ERROR: FUNCTIONAL_SEQKIT_BIN not found or not executable: $FUNCTIONAL_SEQKIT_BIN" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_EGGNOG_ENV" && ! -d "$FUNCTIONAL_EGGNOG_ENV" ]]; then
  echo "ERROR: FUNCTIONAL_EGGNOG_ENV not found or not a directory: $FUNCTIONAL_EGGNOG_ENV" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_EGGNOG_BIN" && ! -x "$FUNCTIONAL_EGGNOG_BIN" ]]; then
  echo "ERROR: FUNCTIONAL_EGGNOG_BIN not found or not executable: $FUNCTIONAL_EGGNOG_BIN" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_EGGNOG_DATA_DIR" && ! -s "$FUNCTIONAL_EGGNOG_DATA_DIR/eggnog.db" ]]; then
  echo "ERROR: FUNCTIONAL_EGGNOG_DATA_DIR does not contain eggnog.db: $FUNCTIONAL_EGGNOG_DATA_DIR" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_EGGNOG_DMND_DB" && ! -s "$FUNCTIONAL_EGGNOG_DMND_DB" ]]; then
  echo "ERROR: FUNCTIONAL_EGGNOG_DMND_DB not found or empty: $FUNCTIONAL_EGGNOG_DMND_DB" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PHASE3_EGGNOG_SUMMARY" && ! -s "$FUNCTIONAL_PHASE3_EGGNOG_SUMMARY" ]]; then
  echo "ERROR: FUNCTIONAL_PHASE3_EGGNOG_SUMMARY not found or empty: $FUNCTIONAL_PHASE3_EGGNOG_SUMMARY" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS" && ! -s "$FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS" ]]; then
  echo "ERROR: FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS not found or empty: $FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PHASE3_DSX_AUDIT" && ! -s "$FUNCTIONAL_PHASE3_DSX_AUDIT" ]]; then
  echo "ERROR: FUNCTIONAL_PHASE3_DSX_AUDIT not found or empty: $FUNCTIONAL_PHASE3_DSX_AUDIT" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PHASE3_PHASE2_SUMMARY" && ! -s "$FUNCTIONAL_PHASE3_PHASE2_SUMMARY" ]]; then
  echo "ERROR: FUNCTIONAL_PHASE3_PHASE2_SUMMARY not found or empty: $FUNCTIONAL_PHASE3_PHASE2_SUMMARY" >&2
  exit 2
fi
if [[ -n "$FUNCTIONAL_PHASE3_PHASE1_SUMMARY" && ! -s "$FUNCTIONAL_PHASE3_PHASE1_SUMMARY" ]]; then
  echo "ERROR: FUNCTIONAL_PHASE3_PHASE1_SUMMARY not found or empty: $FUNCTIONAL_PHASE3_PHASE1_SUMMARY" >&2
  exit 2
fi
if [[ -n "$PROTEIN_DB_FAA" && ! -s "$PROTEIN_DB_FAA" ]]; then
  echo "ERROR: PROTEIN_DB_FAA not found or empty: $PROTEIN_DB_FAA" >&2
  exit 2
fi

NF_CMD=(
  "$NF_BIN" run "$MAIN_NF"
  -profile "$PROFILE"
  -with-trace "${RUN_ROOT}/trace.txt"
  -with-report "${RUN_ROOT}/report.html"
  -with-timeline "${RUN_ROOT}/timeline.html"
)

if [[ -n "$CONFIG" ]]; then
  NF_CMD+=( -c "$CONFIG" )
fi

# Optional param overrides; omit to let nextflow.config drive defaults.
[[ -n "$RUN_READ_QC"    ]] && NF_CMD+=( --run_read_qc "$RUN_READ_QC" )
[[ -n "$RUN_ASSEMBLY"   ]] && NF_CMD+=( --run_assembly "$RUN_ASSEMBLY" )
[[ -n "$RUN_PURGE_DUPS" ]] && NF_CMD+=( --run_purge_dups "$RUN_PURGE_DUPS" )
[[ -n "$RUN_POLISH"     ]] && NF_CMD+=( --run_polish "$RUN_POLISH" )
[[ -n "$RUN_QC"         ]] && NF_CMD+=( --run_qc "$RUN_QC" )
[[ -n "$RUN_REPEAT"     ]] && NF_CMD+=( --run_repeat "$RUN_REPEAT" )
[[ -n "$RUN_ANNOTATION" ]] && NF_CMD+=( --run_annotation "$RUN_ANNOTATION" )
[[ -n "$RUN_MULTIQC"    ]] && NF_CMD+=( --run_multiqc "$RUN_MULTIQC" )

[[ -n "$RUN_FUNCTIONAL_ANNOTATION" ]] && NF_CMD+=( --run_functional_annotation "$RUN_FUNCTIONAL_ANNOTATION" )
[[ -n "$RUN_FUNCTIONAL_PHASE1"      ]] && NF_CMD+=( --run_functional_phase1 "$RUN_FUNCTIONAL_PHASE1" )
[[ -n "$RUN_FUNCTIONAL_EGGNOG"      ]] && NF_CMD+=( --run_functional_eggnog "$RUN_FUNCTIONAL_EGGNOG" )
[[ -n "$RUN_FUNCTIONAL_PHASE2_SUMMARY" ]] && NF_CMD+=( --run_functional_phase2_summary "$RUN_FUNCTIONAL_PHASE2_SUMMARY" )
[[ -n "$RUN_FUNCTIONAL_PHASE3_SUMMARY" ]] && NF_CMD+=( --run_functional_phase3_summary "$RUN_FUNCTIONAL_PHASE3_SUMMARY" )

[[ -n "$RUN_ISOSEQ_EVIDENCE"  ]] && NF_CMD+=( --run_isoseq_evidence "$RUN_ISOSEQ_EVIDENCE" )
[[ -n "$RUN_RNASEQ_EVIDENCE"  ]] && NF_CMD+=( --run_rnaseq_evidence "$RUN_RNASEQ_EVIDENCE" )
[[ -n "$RUN_PROTEIN_EVIDENCE" ]] && NF_CMD+=( --run_protein_evidence "$RUN_PROTEIN_EVIDENCE" )
[[ -n "$RUN_BRAKER3"          ]] && NF_CMD+=( --run_braker3 "$RUN_BRAKER3" )
[[ -n "$RUN_PASA"             ]] && NF_CMD+=( --run_pasa "$RUN_PASA" )

[[ -n "$GENOMESHEET"     ]] && NF_CMD+=( --genomesheet "$GENOMESHEET" )
[[ -n "$ANNOTATIONSHEET" ]] && NF_CMD+=( --annotationsheet "$ANNOTATIONSHEET" )
[[ -n "$FUNCTIONAL_ANNOTATIONSHEET" ]] && NF_CMD+=( --functional_annotationsheet "$FUNCTIONAL_ANNOTATIONSHEET" )
[[ -n "$OUTDIR"          ]] && NF_CMD+=( --outdir "$OUTDIR" )
[[ -z "$OUTDIR"          ]] && NF_CMD+=( --outdir "${PROJECT_DIR}/results/${RUN_TAG}" )
[[ -n "$ENTRY_GENOME_FASTA" ]] && NF_CMD+=( --entry_genome_fasta "$ENTRY_GENOME_FASTA" )
[[ -n "$ENTRY_GENOME_ID"    ]] && NF_CMD+=( --entry_genome_id "$ENTRY_GENOME_ID" )
[[ -n "$ENTRY_SPECIES"      ]] && NF_CMD+=( --entry_species "$ENTRY_SPECIES" )
[[ -n "$ENTRY_GENOME_SIZE"  ]] && NF_CMD+=( --entry_genome_size "$ENTRY_GENOME_SIZE" )
[[ -n "$ENTRY_SEX"          ]] && NF_CMD+=( --entry_sex "$ENTRY_SEX" )
[[ -n "$ENTRY_RUN_TAG"      ]] && NF_CMD+=( --entry_run_tag "$ENTRY_RUN_TAG" )
[[ -n "$ENTRY_ASSEMBLY_STAGE" ]] && NF_CMD+=( --entry_assembly_stage "$ENTRY_ASSEMBLY_STAGE" )
[[ -n "$ENTRY_REPEAT_STAGE" ]] && NF_CMD+=( --entry_repeat_stage "$ENTRY_REPEAT_STAGE" )
[[ -n "$ENTRY_ANNOTATION_STAGE" ]] && NF_CMD+=( --entry_annotation_stage "$ENTRY_ANNOTATION_STAGE" )
[[ -n "$ENTRY_ASSEMBLY_MANIFEST" ]] && NF_CMD+=( --entry_assembly_manifest "$ENTRY_ASSEMBLY_MANIFEST" )
[[ -n "$ENTRY_REPEAT_MANIFEST" ]] && NF_CMD+=( --entry_repeat_manifest "$ENTRY_REPEAT_MANIFEST" )
[[ -n "$ENTRY_STRUCTURAL_MANIFEST" ]] && NF_CMD+=( --entry_structural_manifest "$ENTRY_STRUCTURAL_MANIFEST" )
[[ -n "$ENTRY_GFF3"         ]] && NF_CMD+=( --entry_gff3 "$ENTRY_GFF3" )
[[ -n "$ENTRY_GTF"          ]] && NF_CMD+=( --entry_gtf "$ENTRY_GTF" )
[[ -n "$ENTRY_PROTEIN_FASTA" ]] && NF_CMD+=( --entry_protein_fasta "$ENTRY_PROTEIN_FASTA" )
[[ -n "$ENTRY_CDS_FASTA"    ]] && NF_CMD+=( --entry_cds_fasta "$ENTRY_CDS_FASTA" )
NF_CMD+=( --run_tag "$RUN_TAG" )

[[ -n "$BUSCO_LINEAGE"        ]] && NF_CMD+=( --busco_lineage "$BUSCO_LINEAGE" )
[[ -n "$POLISH_STRATEGY"      ]] && NF_CMD+=( --polish_strategy "$POLISH_STRATEGY" )
[[ -n "$RACON_ROUNDS"         ]] && NF_CMD+=( --racon_rounds "$RACON_ROUNDS" )
[[ -n "$MEDAKA_MODEL"         ]] && NF_CMD+=( --medaka_model "$MEDAKA_MODEL" )
[[ -n "$MEDAKA_IMG"           ]] && NF_CMD+=( --medaka_img "$MEDAKA_IMG" )
[[ -n "$ANNOTATION_MODE"      ]] && NF_CMD+=( --annotation_mode "$ANNOTATION_MODE" )
[[ -n "$PROTEIN_DB_FAA"       ]] && NF_CMD+=( --protein_db_faa "$PROTEIN_DB_FAA" )
[[ -n "$MINIPROT_BIN"         ]] && NF_CMD+=( --miniprot_bin "$MINIPROT_BIN" )
[[ -n "$BRAKER_USE_CONTAINER" ]] && NF_CMD+=( --braker_use_container "$BRAKER_USE_CONTAINER" )
[[ -n "$BRAKER_IMG"           ]] && NF_CMD+=( --braker_img "$BRAKER_IMG" )
[[ -n "$AUGUSTUS_CONFIG_SRC"  ]] && NF_CMD+=( --augustus_config_src "$AUGUSTUS_CONFIG_SRC" )

[[ -n "$FUNCTIONAL_PYTHON"          ]] && NF_CMD+=( --functional_python "$FUNCTIONAL_PYTHON" )
[[ -n "$FUNCTIONAL_SEQKIT_BIN"      ]] && NF_CMD+=( --functional_seqkit_bin "$FUNCTIONAL_SEQKIT_BIN" )
[[ -n "$FUNCTIONAL_FAIL_ON_MISSING" ]] && NF_CMD+=( --functional_fail_on_missing "$FUNCTIONAL_FAIL_ON_MISSING" )
[[ -n "$FUNCTIONAL_SPECIES_INCLUDE" ]] && NF_CMD+=( --functional_species_include "$FUNCTIONAL_SPECIES_INCLUDE" )
[[ -n "$FUNCTIONAL_EGGNOG_ENV" ]] && NF_CMD+=( --functional_eggnog_env "$FUNCTIONAL_EGGNOG_ENV" )
[[ -n "$FUNCTIONAL_EGGNOG_BIN" ]] && NF_CMD+=( --functional_eggnog_bin "$FUNCTIONAL_EGGNOG_BIN" )
[[ -n "$FUNCTIONAL_EGGNOG_DATA_DIR" ]] && NF_CMD+=( --functional_eggnog_data_dir "$FUNCTIONAL_EGGNOG_DATA_DIR" )
[[ -n "$FUNCTIONAL_EGGNOG_DMND_DB" ]] && NF_CMD+=( --functional_eggnog_dmnd_db "$FUNCTIONAL_EGGNOG_DMND_DB" )
[[ -n "$FUNCTIONAL_EGGNOG_EXTRA_ARGS" ]] && NF_CMD+=( --functional_eggnog_extra_args "$FUNCTIONAL_EGGNOG_EXTRA_ARGS" )
[[ -n "$FUNCTIONAL_EGGNOG_SUBSET_IDS" ]] && NF_CMD+=( --functional_eggnog_subset_ids "$FUNCTIONAL_EGGNOG_SUBSET_IDS" )
[[ -n "$FUNCTIONAL_DSX_IDS" ]] && NF_CMD+=( --functional_dsx_ids "$FUNCTIONAL_DSX_IDS" )
[[ -n "$FUNCTIONAL_REQUIRE_DSX_PROPAGATION" ]] && NF_CMD+=( --functional_require_dsx_propagation "$FUNCTIONAL_REQUIRE_DSX_PROPAGATION" )
[[ -n "$FUNCTIONAL_PHASE3_SPECIES" ]] && NF_CMD+=( --functional_phase3_species "$FUNCTIONAL_PHASE3_SPECIES" )
[[ -n "$FUNCTIONAL_PHASE3_EGGNOG_SUMMARY" ]] && NF_CMD+=( --functional_phase3_eggnog_summary "$FUNCTIONAL_PHASE3_EGGNOG_SUMMARY" )
[[ -n "$FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS" ]] && NF_CMD+=( --functional_phase3_eggnog_combined_annotations "$FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS" )
[[ -n "$FUNCTIONAL_PHASE3_DSX_AUDIT" ]] && NF_CMD+=( --functional_phase3_dsx_audit "$FUNCTIONAL_PHASE3_DSX_AUDIT" )
[[ -n "$FUNCTIONAL_PHASE3_PHASE2_SUMMARY" ]] && NF_CMD+=( --functional_phase3_phase2_summary "$FUNCTIONAL_PHASE3_PHASE2_SUMMARY" )
[[ -n "$FUNCTIONAL_PHASE3_PHASE1_SUMMARY" ]] && NF_CMD+=( --functional_phase3_phase1_summary "$FUNCTIONAL_PHASE3_PHASE1_SUMMARY" )
[[ -n "$FUNCTIONAL_PHASE3_REQUIRE_EXISTING" ]] && NF_CMD+=( --functional_phase3_require_existing "$FUNCTIONAL_PHASE3_REQUIRE_EXISTING" )

[[ -n "$RUN_HIFIASM_ONT"  ]] && NF_CMD+=( --run_hifiasm_ont "$RUN_HIFIASM_ONT" )
[[ -n "$HIFIASM_BIN"      ]] && NF_CMD+=( --hifiasm_bin "$HIFIASM_BIN" )
[[ -n "$HIFIASM_EXTRA_ARGS" ]] && NF_CMD+=( --hifiasm_extra_args "$HIFIASM_EXTRA_ARGS" )
NF_CMD+=( --flye_no_alt_contigs "$FLYE_NO_ALT_CONTIGS" )
[[ -n "$WITH_DAG"             ]] && NF_CMD+=( $WITH_DAG )

if [[ "$ENTRY" != "FULL" ]]; then
  NF_CMD+=( -entry "$ENTRY" )
fi

if [[ "$RESUME" == "true" ]]; then
  if [[ -n "$RESUME_SESSION_ID" ]]; then
    NF_CMD+=( -resume "$RESUME_SESSION_ID" )
  else
    NF_CMD+=( -resume )
  fi
fi

echo "============================================================"
echo "PROJECT_DIR=$PROJECT_DIR"
echo "RUN_TAG=$RUN_TAG"
echo "SLURM_JOB_ID=${SLURM_JOB_ID:-local}"
echo "RESUME=$RESUME"
echo "RESUME_SESSION_ID=${RESUME_SESSION_ID:-<not set>}"
echo "CONCURRENT_RUN=$CONCURRENT_RUN"
echo "MODE=$MODE PROFILE=$PROFILE"
echo "ENTRY=$ENTRY"
echo "MAIN_NF=$MAIN_NF"
echo "CONFIG=$CONFIG"
echo "GENOMESHEET=${GENOMESHEET:-<config default>}"
echo "ANNOTATIONSHEET=${ANNOTATIONSHEET:-<config default>}"
echo "FUNCTIONAL_ANNOTATIONSHEET=${FUNCTIONAL_ANNOTATIONSHEET:-<config default>}"
echo "OUTDIR=${OUTDIR:-<config default>}"
echo "ENTRY_GENOME_FASTA=${ENTRY_GENOME_FASTA:-<not set>}"
echo "ENTRY_GENOME_ID=${ENTRY_GENOME_ID:-<not set>}"
echo "ENTRY_SPECIES=${ENTRY_SPECIES:-<not set>}"
echo "ENTRY_GENOME_SIZE=${ENTRY_GENOME_SIZE:-<not set>}"
echo "ENTRY_SEX=${ENTRY_SEX:-<not set>}"
echo "ENTRY_RUN_TAG=${ENTRY_RUN_TAG:-<not set>}"
echo "ENTRY_ASSEMBLY_STAGE=${ENTRY_ASSEMBLY_STAGE:-<not set>}"
echo "ENTRY_REPEAT_STAGE=${ENTRY_REPEAT_STAGE:-<not set>}"
echo "ENTRY_ANNOTATION_STAGE=${ENTRY_ANNOTATION_STAGE:-<not set>}"
echo "ENTRY_ASSEMBLY_MANIFEST=${ENTRY_ASSEMBLY_MANIFEST:-<config default>}"
echo "ENTRY_REPEAT_MANIFEST=${ENTRY_REPEAT_MANIFEST:-<config default>}"
echo "ENTRY_STRUCTURAL_MANIFEST=${ENTRY_STRUCTURAL_MANIFEST:-<config default>}"
echo "ENTRY_GFF3=${ENTRY_GFF3:-<not set>}"
echo "ENTRY_GTF=${ENTRY_GTF:-<not set>}"
echo "ENTRY_PROTEIN_FASTA=${ENTRY_PROTEIN_FASTA:-<not set>}"
echo "ENTRY_CDS_FASTA=${ENTRY_CDS_FASTA:-<not set>}"
echo "NXF_HOME=$NXF_HOME"
echo "NXF_CACHE_DIR=$NXF_CACHE_DIR"
echo "RUN_ROOT=$RUN_ROOT"
echo "RUN_LOG_DIR=$RUN_LOG_DIR"
echo "CONTROLLER_LOCK_DIR=$CONTROLLER_LOCK_DIR"
echo "NXF_WORK=$NXF_WORK"
echo "NXF_TEMP=$NXF_TEMP"
echo "TMPDIR=$TMPDIR"
echo "PWD=$(pwd)"
echo "NF_BIN=$NF_BIN"
echo "POLISH_STRATEGY supplied=${POLISH_STRATEGY_SUPPLIED} effective=${POLISH_STRATEGY_EFFECTIVE}"
echo "RACON_ROUNDS=${RACON_ROUNDS:-<config default>}"
echo "MEDAKA_MODEL=${MEDAKA_MODEL:-<config default>}"
echo "MEDAKA_IMG=${MEDAKA_IMG:-<config default>}"
echo "RUN_ANNOTATION=${RUN_ANNOTATION:-<config default>}"
echo "RUN_FUNCTIONAL_ANNOTATION=${RUN_FUNCTIONAL_ANNOTATION:-<config default>}"
echo "RUN_FUNCTIONAL_PHASE1=${RUN_FUNCTIONAL_PHASE1:-<config default>}"
echo "RUN_FUNCTIONAL_EGGNOG=${RUN_FUNCTIONAL_EGGNOG:-<config default>}"
echo "RUN_FUNCTIONAL_PHASE2_SUMMARY=${RUN_FUNCTIONAL_PHASE2_SUMMARY:-<config default>}"
echo "RUN_FUNCTIONAL_PHASE3_SUMMARY=${RUN_FUNCTIONAL_PHASE3_SUMMARY:-<config default>}"
echo "FUNCTIONAL_PYTHON=${FUNCTIONAL_PYTHON:-<config default>}"
echo "FUNCTIONAL_SEQKIT_BIN=${FUNCTIONAL_SEQKIT_BIN:-<config default>}"
echo "FUNCTIONAL_FAIL_ON_MISSING=${FUNCTIONAL_FAIL_ON_MISSING:-<config default>}"
echo "FUNCTIONAL_SPECIES_INCLUDE=${FUNCTIONAL_SPECIES_INCLUDE:-<config default>}"
echo "FUNCTIONAL_EGGNOG_ENV=${FUNCTIONAL_EGGNOG_ENV:-<config default>}"
echo "FUNCTIONAL_EGGNOG_BIN=${FUNCTIONAL_EGGNOG_BIN:-<config default>}"
echo "FUNCTIONAL_EGGNOG_DATA_DIR=${FUNCTIONAL_EGGNOG_DATA_DIR:-<config default>}"
echo "FUNCTIONAL_EGGNOG_DMND_DB=${FUNCTIONAL_EGGNOG_DMND_DB:-<config default>}"
echo "FUNCTIONAL_EGGNOG_EXTRA_ARGS=${FUNCTIONAL_EGGNOG_EXTRA_ARGS:-<config default>}"
echo "FUNCTIONAL_EGGNOG_SUBSET_IDS=${FUNCTIONAL_EGGNOG_SUBSET_IDS:-<config default>}"
echo "FUNCTIONAL_DSX_IDS=${FUNCTIONAL_DSX_IDS:-<config default>}"
echo "FUNCTIONAL_REQUIRE_DSX_PROPAGATION=${FUNCTIONAL_REQUIRE_DSX_PROPAGATION:-<config default>}"
echo "FUNCTIONAL_PHASE3_SPECIES=${FUNCTIONAL_PHASE3_SPECIES:-<config default>}"
echo "FUNCTIONAL_PHASE3_EGGNOG_SUMMARY=${FUNCTIONAL_PHASE3_EGGNOG_SUMMARY:-<config default>}"
echo "FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS=${FUNCTIONAL_PHASE3_EGGNOG_COMBINED_ANNOTATIONS:-<config default>}"
echo "FUNCTIONAL_PHASE3_DSX_AUDIT=${FUNCTIONAL_PHASE3_DSX_AUDIT:-<config default>}"
echo "FUNCTIONAL_PHASE3_PHASE2_SUMMARY=${FUNCTIONAL_PHASE3_PHASE2_SUMMARY:-<config default>}"
echo "FUNCTIONAL_PHASE3_PHASE1_SUMMARY=${FUNCTIONAL_PHASE3_PHASE1_SUMMARY:-<config default>}"
echo "FUNCTIONAL_PHASE3_REQUIRE_EXISTING=${FUNCTIONAL_PHASE3_REQUIRE_EXISTING:-<config default>}"
echo "RUN_ISOSEQ_EVIDENCE=${RUN_ISOSEQ_EVIDENCE:-<config default>}"
echo "RUN_RNASEQ_EVIDENCE=${RUN_RNASEQ_EVIDENCE:-<config default>}"
echo "RUN_PROTEIN_EVIDENCE=${RUN_PROTEIN_EVIDENCE:-<config default>}"
echo "RUN_BRAKER3=${RUN_BRAKER3:-<config default>}"
echo "RUN_PASA=${RUN_PASA:-<config default>}"
echo "RUN_HIFIASM_ONT=${RUN_HIFIASM_ONT:-<config default>}"
echo "HIFIASM_BIN=${HIFIASM_BIN:-<config default>}"
echo "HIFIASM_EXTRA_ARGS=${HIFIASM_EXTRA_ARGS:-<config default>}"
echo "FLYE_NO_ALT_CONTIGS=$FLYE_NO_ALT_CONTIGS"
"$NF_BIN" -version || true

echo "Config-resolved manifests/paths should come from nextflow.config unless overridden."
echo "Command:"
printf '  %q' "${NF_CMD[@]}"
echo
echo "============================================================"

GIT_COMMIT="$(git rev-parse HEAD 2>/dev/null || echo UNKNOWN)"
GIT_STATUS="$(git status --short 2>/dev/null | sed ':a;N;$!ba;s/\n/; /g' || echo UNKNOWN)"
LAUNCH_TS="$(date -Is)"
HOSTNAME_VALUE="$(hostname)"
export RUN_TAG MODE ENTRY RESUME RESUME_SESSION_ID CONCURRENT_RUN PROJECT_DIR NXF_HOME NXF_CACHE_DIR NXF_WORK NXF_TEMP PROFILE CONFIG
export CONTROLLER_LOCK_DIR
export GENOMESHEET ANNOTATIONSHEET FUNCTIONAL_ANNOTATIONSHEET OUTDIR
export ENTRY_GENOME_ID ENTRY_RUN_TAG ENTRY_ASSEMBLY_STAGE ENTRY_REPEAT_STAGE ENTRY_ANNOTATION_STAGE
export ENTRY_ASSEMBLY_MANIFEST ENTRY_REPEAT_MANIFEST ENTRY_STRUCTURAL_MANIFEST ENTRY_GENOME_FASTA
export ENTRY_GFF3 ENTRY_GTF ENTRY_PROTEIN_FASTA ENTRY_CDS_FASTA
export POLISH_STRATEGY RACON_ROUNDS MEDAKA_MODEL MEDAKA_IMG
export FLYE_NO_ALT_CONTIGS
export SLURM_JOB_ID="${SLURM_JOB_ID:-local}"
{
  printf 'field\tvalue\n'
  printf 'run_tag\t%s\n' "$RUN_TAG"
  printf 'slurm_job_id\t%s\n' "$SLURM_JOB_ID"
  printf 'resume\t%s\n' "$RESUME"
  printf 'resume_session_id\t%s\n' "${RESUME_SESSION_ID:-}"
  printf 'entry\t%s\n' "$ENTRY"
  printf 'mode\t%s\n' "$MODE"
  printf 'profile\t%s\n' "$PROFILE"
  printf 'git_commit\t%s\n' "$GIT_COMMIT"
  printf 'git_status\t%s\n' "$GIT_STATUS"
  printf 'hostname\t%s\n' "$HOSTNAME_VALUE"
  printf 'timestamp\t%s\n' "$LAUNCH_TS"
  printf 'nxf_home\t%s\n' "$NXF_HOME"
  printf 'nxf_cache_dir\t%s\n' "$NXF_CACHE_DIR"
  printf 'nxf_work\t%s\n' "$NXF_WORK"
  printf 'controller_lock_dir\t%s\n' "$CONTROLLER_LOCK_DIR"
  printf 'flye_no_alt_contigs\t%s\n' "$FLYE_NO_ALT_CONTIGS"
  printf 'launch_command\t'
  printf '%q ' "${NF_CMD[@]}"
  printf '\n'
} > "${RUN_ROOT}/launch_metadata.tsv"

python3 - "${RUN_ROOT}/effective_params.json" "${NF_CMD[@]}" <<PY
import json
import os
import sys

keys = [
    'RUN_TAG', 'SLURM_JOB_ID', 'MODE', 'ENTRY', 'RESUME', 'RESUME_SESSION_ID',
    'CONCURRENT_RUN', 'PROJECT_DIR', 'NXF_HOME', 'NXF_CACHE_DIR', 'NXF_WORK',
    'NXF_TEMP', 'CONTROLLER_LOCK_DIR', 'PROFILE', 'CONFIG',
    'GENOMESHEET', 'ANNOTATIONSHEET', 'FUNCTIONAL_ANNOTATIONSHEET', 'OUTDIR',
    'ENTRY_GENOME_ID', 'ENTRY_RUN_TAG', 'ENTRY_ASSEMBLY_STAGE',
    'ENTRY_REPEAT_STAGE', 'ENTRY_ANNOTATION_STAGE', 'ENTRY_ASSEMBLY_MANIFEST',
    'ENTRY_REPEAT_MANIFEST', 'ENTRY_STRUCTURAL_MANIFEST', 'ENTRY_GENOME_FASTA',
    'ENTRY_GFF3', 'ENTRY_GTF', 'ENTRY_PROTEIN_FASTA', 'ENTRY_CDS_FASTA',
    'POLISH_STRATEGY', 'RACON_ROUNDS', 'MEDAKA_MODEL', 'MEDAKA_IMG',
    'FLYE_NO_ALT_CONTIGS',
]
data = {key: os.environ.get(key, '') for key in keys}
data['effective_outdir'] = os.environ.get('OUTDIR') or os.path.join(os.environ['PROJECT_DIR'], 'results', os.environ['RUN_TAG'])
data['launch_command'] = sys.argv[2:] if len(sys.argv) > 2 else []
with open(sys.argv[1], 'w', encoding='utf-8') as handle:
    json.dump(data, handle, indent=2, sort_keys=True)
    handle.write('\\n')
PY

"${NF_CMD[@]}"


### USAGE ###
#
# Standard full run:
# sbatch Run_nf_gen-annot.sh
#
# Named assembly entry:
# sbatch --export=ALL,ENTRY=ASSEMBLY Run_nf_gen-annot.sh
#
# Resume an existing completed/partial run tag:
# sbatch --export=ALL,RESUME=true,RUN_TAG=<original_run_tag> Run_nf_gen-annot.sh
#
# Resume an explicit Nextflow session ID inside the run-specific cache:
# sbatch --export=ALL,RESUME=true,RUN_TAG=<original_run_tag>,RESUME_SESSION_ID=<session_id> Run_nf_gen-annot.sh
#
# Annotation evidence-prep pass using pass2 files and an explicit expanded manifest:
# sbatch --export=ALL,MODE=annotation_prep,RESUME=true,RUN_TAG=<original_run_tag>,\
#   MAIN_NF=main.annotation_pass2.nf,CONFIG=nextflow.annotation_pass2.config,\
#   ANNOTATIONSHEET=/scratch/vzf0010/gen_annot/manifests/annotationsheet.tsv \
#   Run_nf_gen-annot.sh
#
# Functional annotation Phase 1 smoke test only:
# sbatch --export=ALL,MODE=functional_phase1 \
#   Run_nf_gen-annot.sh
#
# Functional annotation Phase 1 with explicit phase1 files:
# sbatch --export=ALL,MODE=functional_phase1,\
#   MAIN_NF=main.functional_phase1.nf,CONFIG=nextflow.functional_phase1.config,\
#   FUNCTIONAL_ANNOTATIONSHEET=/scratch/vzf0010/gen_annot/manifests/functional_annotation.tsv \
#   Run_nf_gen-annot.sh
#
# Functional annotation Phase 2 EggNOG for selected manifest species:
# sbatch --export=ALL,MODE=functional_phase2_eggnog,\
#   MAIN_NF=main.functional_phase2.nf,CONFIG=nextflow.functional_phase2.config,\
#   FUNCTIONAL_SPECIES_INCLUDE=<species_or_assembly_name> \
#   Run_nf_gen-annot.sh
#
# Optional subset-only EggNOG smoke test, much faster than whole-proteome EggNOG:
# sbatch --export=ALL,MODE=functional_phase2_eggnog,\
#   MAIN_NF=main.functional_phase2.nf,CONFIG=nextflow.functional_phase2.config,\
#   FUNCTIONAL_SPECIES_INCLUDE=<species_or_assembly_name>,\
#   FUNCTIONAL_EGGNOG_SUBSET_IDS=<protein_id_1>,<protein_id_2> \
#   Run_nf_gen-annot.sh
#
# Functional annotation Phase 3 final reporting only. This consumes existing
# Phase 1/2 outputs and does not rerun EggNOG or genome-build branches:
# sbatch --export=ALL,MODE=functional_phase3_summary,\
#   FUNCTIONAL_SPECIES_INCLUDE=<species_or_assembly_name>,FUNCTIONAL_PHASE3_SPECIES=<species_or_assembly_name> \
#   Run_nf_gen-annot.sh
#
# Turn on BRAKER only after the braker.pl smoke test passes:
# sbatch --export=ALL,MODE=annotation_braker,RESUME=true,RUN_TAG=<original_run_tag> Run_nf_gen-annot.sh

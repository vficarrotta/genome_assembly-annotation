#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GENOMESHEET="$ROOT_DIR/manifests/genomesheet.tsv"
ANNOTATIONSHEET="$ROOT_DIR/manifests/annotationsheet.tsv"
FUNCTIONAL_ANNOTATIONSHEET="$ROOT_DIR/manifests/functional_annotation.tsv"
CHECK_PATHS=true

usage() {
  cat <<'USAGE'
Usage: scripts/validate_manifest_paths.sh [--schema-only] [--genomesheet PATH] [--annotationsheet PATH] [--functional-annotationsheet PATH]

Validates manifest schemas and, unless --schema-only is used, verifies absolute
HPC files/globs resolve on the machine where the script is run.

Run --schema-only locally when /scratch data are unavailable.
Run without --schema-only on Easley/HPC.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --schema-only)
      CHECK_PATHS=false
      shift
      ;;
    --genomesheet)
      GENOMESHEET="${2:?missing value for --genomesheet}"
      shift 2
      ;;
    --annotationsheet)
      ANNOTATIONSHEET="${2:?missing value for --annotationsheet}"
      shift 2
      ;;
    --functional-annotationsheet)
      FUNCTIONAL_ANNOTATIONSHEET="${2:?missing value for --functional-annotationsheet}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

require_file() {
  local path="$1"
  local label="$2"
  if [[ ! -s "$path" ]]; then
    echo "ERROR: $label not found or empty: $path" >&2
    exit 1
  fi
}

require_file "$GENOMESHEET" "genomesheet"
require_file "$ANNOTATIONSHEET" "annotationsheet"
require_file "$FUNCTIONAL_ANNOTATIONSHEET" "functional annotationsheet"

awk -F '\t' '
function fail(msg) { print "ERROR: genomesheet: " msg > "/dev/stderr"; bad=1 }
NR == 1 {
  for (i=1; i<=NF; i++) col[$i]=i
  required[1]="genome_id"; required[2]="species"; required[3]="ont_pass_glob"
  required[4]="genome_size"; required[5]="sex"; required[6]="ref_fasta"; required[7]="notes"
  for (i=1; i<=7; i++) if (!(required[i] in col)) fail("missing required column " required[i])
  next
}
NR > 1 {
  gid=$col["genome_id"]
  glob=$col["ont_pass_glob"]
  if (gid == "") fail("empty genome_id at line " NR)
  if (gid in seen) fail("duplicate genome_id " gid " at line " NR)
  seen[gid]=1
  if (glob == "") fail("missing ont_pass_glob for " gid)
  if (glob !~ /^\//) fail("ont_pass_glob is not an absolute path for " gid ": " glob)
}
END { if (bad) exit 1 }
' "$GENOMESHEET"

awk -F '\t' '
FNR == NR {
  if (FNR == 1) {
    for (i=1; i<=NF; i++) gcol[$i]=i
    next
  }
  valid_gid[$gcol["genome_id"]]=1
  next
}
function fail(msg) { print "ERROR: annotationsheet: " msg > "/dev/stderr"; bad=1 }
FNR == 1 {
  for (i=1; i<=NF; i++) col[$i]=i
  split("genome_id species evidence_type sample_id tissue developmental_stage sex read_layout strandedness platform transcripts_fasta flnc_bam proteins_faa rnaseq_r1 rnaseq_r2 run_annotation notes", required, " ")
  for (i=1; i<=length(required); i++) if (!(required[i] in col)) fail("missing required column " required[i])
  next
}
FNR > 1 {
  gid=$col["genome_id"]
  ev=tolower($col["evidence_type"])
  sample=$col["sample_id"]
  read_layout=tolower($col["read_layout"])
  transcripts=$col["transcripts_fasta"]
  proteins=$col["proteins_faa"]
  r1=$col["rnaseq_r1"]
  r2=$col["rnaseq_r2"]

  if (gid == "") fail("empty genome_id at line " FNR)
  if (!(gid in valid_gid)) fail("unknown genome_id " gid " at line " FNR)
  if (sample == "") fail("empty sample_id at line " FNR)
  key=gid SUBSEP ev SUBSEP sample
  if (key in seen_sample) fail("duplicate sample_id within genome/evidence context: " gid "/" ev "/" sample)
  seen_sample[key]=1

  if (!(ev == "isoseq" || ev == "rnaseq_short" || ev == "rnaseq" || ev == "short_rna" || ev == "short-read-rna" || ev == "protein")) {
    fail("unsupported evidence_type " ev " at line " FNR)
  }
  if (ev == "isoseq" && (transcripts == "" || transcripts == "." || transcripts == "NA")) {
    fail("isoseq row missing transcripts_fasta for " gid ":" sample)
  }
  if ((ev == "rnaseq_short" || ev == "rnaseq" || ev == "short_rna" || ev == "short-read-rna")) {
    if (r1 == "" || r1 == "." || r1 == "NA") fail("RNA row missing rnaseq_r1 for " gid ":" sample)
    if (read_layout != "single" && (r2 == "" || r2 == "." || r2 == "NA")) fail("paired RNA row missing rnaseq_r2 for " gid ":" sample)
    if (r1 ~ /,/) fail("rnaseq_r1 contains comma for " gid ":" sample)
    if (r2 ~ /,/) fail("rnaseq_r2 contains comma for " gid ":" sample)
  }
  if (ev == "protein" && (proteins == "" || proteins == "." || proteins == "NA")) {
    fail("protein row missing proteins_faa for " gid ":" sample)
  }

  split("transcripts_fasta flnc_bam proteins_faa rnaseq_r1 rnaseq_r2", path_cols, " ")
  for (i=1; i<=length(path_cols); i++) {
    v=$col[path_cols[i]]
    if (v != "" && v != "." && v != "NA" && v !~ /^\//) {
      fail(path_cols[i] " is not an absolute path for " gid ":" sample ": " v)
    }
  }
}
END { if (bad) exit 1 }
' "$GENOMESHEET" "$ANNOTATIONSHEET"

awk -F '\t' '
function fail(msg) { print "ERROR: functional_annotation.tsv: " msg > "/dev/stderr"; bad=1 }
NR == 1 {
  for (i=1; i<=NF; i++) col[$i]=i
  split("species assembly_name genome_fasta gff3 gtf protein_fasta cds_fasta functional_annotation_tsv dsxA dsxB dsx_genomic_region dsx_protein_fasta dsx_cds_fasta manuscript_doi source_url resource_role notes", required, " ")
  for (i=1; i<=length(required); i++) if (!(required[i] in col)) fail("missing required column " required[i])
  next
}
NR > 1 {
  if ($col["species"] == "") fail("empty species at line " NR)
  split("genome_fasta gff3 gtf protein_fasta cds_fasta functional_annotation_tsv dsxA dsxB dsx_genomic_region dsx_protein_fasta dsx_cds_fasta", path_cols, " ")
  for (i=1; i<=length(path_cols); i++) {
    v=$col[path_cols[i]]
    if (v != "" && v != "." && v != "NA" && v !~ /^\//) {
      fail(path_cols[i] " is not an absolute path at line " NR ": " v)
    }
  }
}
END { if (bad) exit 1 }
' "$FUNCTIONAL_ANNOTATIONSHEET"

collect_paths() {
  awk -F '\t' '
  FNR == 1 {
    delete col
    for (i=1; i<=NF; i++) col[$i]=i
    next
  }
  FILENAME ~ /genomesheet.tsv$/ {
    if ("ont_pass_glob" in col) print $col["ont_pass_glob"]
    if ("ref_fasta" in col) print $col["ref_fasta"]
    next
  }
  FILENAME ~ /annotationsheet.tsv$/ {
    split("transcripts_fasta flnc_bam proteins_faa rnaseq_r1 rnaseq_r2", fields, " ")
    for (i=1; i<=length(fields); i++) if (fields[i] in col) print $col[fields[i]]
    next
  }
  FILENAME ~ /functional_annotation.tsv$/ {
    split("genome_fasta gff3 gtf protein_fasta cds_fasta functional_annotation_tsv dsxA dsxB dsx_genomic_region dsx_protein_fasta dsx_cds_fasta", fields, " ")
    for (i=1; i<=length(fields); i++) if (fields[i] in col) print $col[fields[i]]
  }
  ' "$GENOMESHEET" "$ANNOTATIONSHEET" "$FUNCTIONAL_ANNOTATIONSHEET" \
    | awk 'NF && $0 != "." && $0 != "NA" { print }' \
    | sort -u
}

check_one_path() {
  local path="$1"
  if [[ "$path" != /* ]]; then
    echo "ERROR: path is not absolute: $path" >&2
    return 1
  fi
  if [[ "$path" == *[\*\?\[]* ]]; then
    if ! compgen -G "$path" >/dev/null; then
      echo "ERROR: glob did not match any files: $path" >&2
      return 1
    fi
  elif [[ ! -e "$path" ]]; then
    echo "ERROR: file does not exist: $path" >&2
    return 1
  fi
}

if [[ "$CHECK_PATHS" == true ]]; then
  echo "Checking manifest file/glob paths on this host..."
  missing=0
  while IFS= read -r path; do
    if ! check_one_path "$path"; then
      missing=1
    fi
  done < <(collect_paths)
  if [[ "$missing" -ne 0 ]]; then
    exit 1
  fi
else
  echo "Schema-only validation complete; skipped HPC file/glob existence checks."
fi

echo "Manifest validation passed."

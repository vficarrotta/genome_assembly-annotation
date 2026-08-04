# Proposed Target Architecture

## Goals

- Preserve current run scoping, manifests, and assembly comparison reproducibility.
- Make Medaka-only the future primary Flye consensus path without removing Racon.
- Keep hifiasm-ONT as an experimental candidate.
- Add Liftoff, EGAPx, and BRAKER4 as separate annotation backend tracks.
- Avoid unsafe nested Nextflow/Snakemake scheduler ownership.
- Avoid declaring one annotation canonical until a reconciliation stage exists.

## Proposed Workflow Graph

```text
READ_QC
  -> ASSEMBLY_PRIMARY_FLYE
       -> FLYE
       -> purge_dups
       -> polish backend selector
            production default: Medaka
            legacy optional: Racon -> Medaka
            legacy optional: Racon only
            experimental optional: Dorado polish
            optional: none
       -> assembly QC
       -> mapping QC
       -> assembly evidence manifest
       -> assembly_outputs.tsv

  -> ASSEMBLY_CANDIDATE_HIFIASM_ONT
       -> hifiasm-ONT
       -> candidate assembly QC
       -> candidate mapping QC
       -> assembly_outputs.tsv rows with is_final=false
       -> assembly_candidate_comparison.tsv

final Flye-derived assembly
  -> custom repeat annotation
       -> EDTA
       -> RepeatMasker
       -> repeat_outputs.tsv

softmasked genome and evidence manifests
  -> structural backend handoff manifests
       -> Liftoff backend
       -> EGAPx backend
       -> BRAKER3 legacy backend
       -> BRAKER4 backend
       -> import completed backend outputs
       -> annotation_backend_outputs.tsv

annotation backend outputs
  -> optional backend QC
  -> optional reconciliation/canonicalization
  -> functional annotation per selected backend or reconciled set
       -> EggNOG
       -> Pfam if implemented or external-imported
       -> summaries
```

## Production Default Paths

Assembly production default should eventually be:

```text
Flye 2.9.6 -> purge_dups -> Medaka 2.2.2 -> assembly QC -> mapping QC
```

Current output names should remain stable where possible:

- Flye: `assembly.fasta`
- purge_dups: `purged.fa`
- Medaka: `consensus.fasta`
- final assembly handoff: stage `final_assembly`

## Optional Legacy Paths

Racon remains available for:

- `racon_medaka`
- `racon_only`
- explicit `racon_rounds`
- current assembly comparison scripts
- exact reproduction of current run manifests

Proposed polish aliases:

```text
medaka       -> medaka_only
racon_medaka -> racon_medaka
racon        -> racon_only
none         -> none
dorado       -> new experimental Dorado polish backend
```

Keep old values in manifests exactly as supplied or record both `polish_strategy` and `polish_strategy_canonical` in a new provenance file. Do not change the current assembly manifest schema until compatibility is verified.

## Experimental Paths

hifiasm-ONT:

- Runs from ONT reads in parallel.
- Not purged or polished.
- Not final by default.
- QC and mapping QC run for comparison only.

Dorado polish:

- Experimental backend.
- Should not replace Medaka default until explicitly validated.
- Should publish distinct evidence and model/version provenance.
- Should not reuse `medaka/consensus.fasta` names.

## Annotation Backends

Backends should coexist as peers:

- `liftoff`: old annotation projection and identifier continuity.
- `egapx`: RefSeq-like independent annotation track.
- `braker3`: legacy evidence-driven track.
- `braker4`: future evidence-driven track and QC track.
- `reconciled`: future integrated/canonical annotation, only after explicit reconciliation.

No backend should be implicitly canonical. Functional annotation should accept:

- one selected backend;
- multiple backend tracks;
- or a future reconciled track.

## Annotation Backend Manifest

Recommended new manifest:

```text
genome_id
species
run_tag
backend
backend_run_tag
backend_version
stage
artifact
path
size_bytes
sha256
is_candidate
is_canonical
created_at
source_assembly_run_tag
source_repeat_run_tag
source_genome_fasta
source_softmasked_fasta
log_path
notes
```

Artifact values:

- `gff3`
- `gtf`
- `protein_fasta`
- `cds_fasta`
- `transcript_fasta`
- `genome_fasta`
- `qc_report`
- `run_log`
- `command`
- `versions`

Stages:

- `liftoff`
- `egapx`
- `braker3`
- `braker4`
- `reconciled`

Compatibility:

- Continue writing current `structural_annotation_outputs.tsv` for BRAKER3.
- Add `annotation_backend_outputs.tsv` for multi-backend coexistence.
- Later, generate legacy structural manifest rows from a selected backend only when explicitly requested.

## EGAPx Boundary

Preferred boundary:

```text
gen_annot creates EGAPx input manifest and exits/continues
external EGAPx launcher owns EGAPx Nextflow run
gen_annot imports completed EGAPx output manifest
```

Rationale: avoids nested Nextflow/SLURM, keeps EGAPx cache/resume independent, and makes failure/cancellation ownership explicit.

## BRAKER4 Boundary

Preferred boundary:

```text
gen_annot creates BRAKER4 input manifest and evidence bundle
external BRAKER4/Snakemake launcher owns Snakemake and any SLURM executor jobs
gen_annot imports completed BRAKER4 output manifest
```

Rationale: avoids a Nextflow worker launching uncontrolled Snakemake SLURM jobs.

## Functional Annotation

Functional annotation should become backend-aware:

```text
annotation_backend_outputs.tsv
  -> select backend(s)
  -> validate complete product set
  -> FUNCTIONAL_FASTA_STATS per backend
  -> EggNOG per backend protein FASTA
  -> optional Pfam per backend protein FASTA
  -> backend-aware summary
```

Current Zerene/dsx reporting should remain as an optional specialized report, not a required generic phase.

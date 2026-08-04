# Validation Plan

## Static And Configuration Validation

- `bash -n Run_nf_gen-annot.sh`
- `git diff --check`
- Nextflow syntax/config parse if installed:
  - `nextflow config -profile slurm`
  - `nextflow config -profile local`
  - `nextflow run main.nf -entry READ_QC -profile local -stub-run` when safe fixtures exist
- Validate LF line endings for edited files.
- Confirm no raw FASTQ publishing is introduced.

## Output Contract Regression

For each compatibility-sensitive patch, compare:

- `assembly_outputs.tsv` header and stage values.
- `repeat_outputs.tsv` header and stage values.
- `structural_annotation_outputs.tsv` header and BRAKER3 rows.
- `results/<run_tag>/<genome_id>/assembly_stages/*` directory names.
- `assembly_candidate_comparison.tsv` columns.
- MultiQC custom-content filenames.

## Nextflow Preview Or Stub Runs

Use tiny fixtures or `-stub-run` only after adding safe stubs. Required entries:

- `READ_QC`
- `ASSEMBLY`
- `ASSEMBLY_QC`
- `REPEAT_ANNOTATION`
- `STRUCTURAL_ANNOTATION`
- `FUNCTIONAL_ANNOTATION`
- default no-`-entry` `FULL`

Check that named workflow emits are defined in all parameter branches.

## Assembly-Only Smoke Tests

Run on a tiny test genome/read fixture or a bounded real sample only after current assembly tests complete.

Scenarios:

- Default assembly path.
- `RUN_HIFIASM_ONT=false`.
- `RUN_HIFIASM_ONT=true`.
- `RUN_PURGE_DUPS=true`.
- `RUN_QC=true,RUN_MAPPING_QC=true`.

Expected:

- Flye-derived final assembly remains `is_final=true`.
- hifiasm rows remain `is_final=false`.
- Run-scoped cache/work/results/manifests are isolated.

## Medaka-Only Smoke Tests

Scenarios:

- `POLISH_STRATEGY=medaka`
- `POLISH_STRATEGY=medaka_only`
- `MEDAKA_MODEL=auto`
- explicit `MEDAKA_MODEL=<model>`

Expected:

- Medaka receives purged FASTA directly when Racon is disabled.
- `selected_model.txt` is published.
- `medaka/consensus.fasta` remains the Medaka output.
- Assembly manifest final row resolves to Medaka output.

## Legacy Racon Reproducibility Tests

Scenarios:

- `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=1`
- `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=2`
- `POLISH_STRATEGY=racon_only,RACON_ROUNDS=1`
- `POLISH_STRATEGY=racon,RACON_ROUNDS=1` if alias added

Expected:

- `racon/racon.fasta` exists.
- Per-round FASTAs and manifest fragments exist.
- Existing comparison script remains valid.

## Dorado Experimental Tests

Before real runs:

- Verify Dorado executable/container exists.
- Verify model/device options are explicit.
- Run dry-run/preflight only.

After implementation:

- Tiny fixture polish.
- Confirm Dorado evidence stage does not overwrite Medaka or Racon evidence.
- Confirm Dorado is not default.

## Backend Handoff Tests

Create mock backend output manifests with tiny files:

- Liftoff complete set.
- EGAPx complete set.
- BRAKER4 complete set.
- Missing GFF3.
- Duplicate complete sets.
- Nonexistent path.

Expected:

- Import succeeds only for complete valid sets.
- Ambiguous lookups fail clearly.
- Explicit path overrides remain highest precedence.

## EGAPx Dry-Run Tests

Preferred:

- Generate EGAPx input manifest from a completed repeat handoff.
- Run EGAPx external launcher in dry-run or validation mode.
- Confirm no parent Nextflow worker submits child SLURM jobs.
- Import mock completed EGAPx outputs.

If local fallback is evaluated:

- Confirm EGAPx local executor/no-submit mode.
- Confirm cache/work/logs are under a backend run root.

## BRAKER4 Dry-Run Tests

Preferred:

- Generate BRAKER4 input manifest and evidence BAM manifest.
- Run BRAKER4/Snakemake external launcher with `--dry-run`.
- Confirm Snakemake SLURM executor ownership belongs to external launcher, not parent Nextflow worker.
- Import mock completed BRAKER4 outputs.

If local fallback is evaluated:

- Run Snakemake local dry-run inside one allocation.
- Confirm no nested SLURM submission occurs.

## Old-Assembly Annotation Wiring Tests

Use explicit and manifest-resolved inputs:

- `ENTRY=ASSEMBLY_QC,ENTRY_GENOME_FASTA=<old.fa>`
- `ENTRY=REPEAT_ANNOTATION,ENTRY_GENOME_FASTA=<old.fa>`
- `ENTRY=STRUCTURAL_ANNOTATION,ENTRY_GENOME_FASTA=<old.softmasked.fa>`
- `ENTRY=FUNCTIONAL_ANNOTATION,ENTRY_GFF3=...,ENTRY_GTF=...,ENTRY_PROTEIN_FASTA=...,ENTRY_CDS_FASTA=...`

Expected:

- Later entries do not rerun upstream stages unnecessarily.
- Entry-specific validation errors are clear.

## Final-Assembly Production Tests

After all modernization patches and after current assembly tests complete:

- Full production assembly with default Medaka-only path.
- Legacy Racon+Medaka comparison reproduction.
- hifiasm candidate comparison.
- Repeat annotation.
- Backend import for at least one annotation track.
- Functional annotation on selected backend.

## Wrapper Validation

Scenarios:

- Fresh run without `RUN_TAG` generates `YYYYMMDD_HHMMSS_<SLURM_JOB_ID-or-local>`.
- `CONCURRENT_RUN=true` without `RUN_TAG` fails.
- Existing `runs/<run_tag>` without `RESUME=true` fails.
- `RESUME=true,RUN_TAG=<run_tag>` reuses `runs/<run_tag>/.nextflow` and `runs/<run_tag>/work`.
- `RESUME_SESSION_ID=<session>` emits `-resume <session>`.
- Controller lock blocks a second launcher with same `RUN_TAG`.

## MultiQC Regression

Inputs:

- Existing read QC.
- Existing assembly QC.
- Stage QC for Flye/purged/Racon/Medaka.
- hifiasm candidate QC.
- New backend QC custom content if added.

Expected:

- Existing custom content tables remain present.
- New tables do not suppress old sections.

# Nested Workflow Analysis

## Summary Recommendation

EGAPx and BRAKER4 should not initially be implemented as ordinary single-command Nextflow processes that launch uncontrolled nested schedulers.

Preferred integration for both backends:

```text
parent gen_annot run produces backend input manifest
-> separate backend launcher owns EGAPx or BRAKER4 execution and scheduler state
-> completed outputs are imported into gen_annot through explicit manifests
-> gen_annot records backend products without declaring a canonical annotation
```

Fallback integration:

```text
run backend locally inside one explicitly sized parent allocation, with nested executor disabled
```

This fallback is appropriate only for small dry-runs or if backend documentation confirms a supported local/no-scheduler mode.

## Pattern 1: Parent Nextflow Process Running EGAPx Locally In One Allocation

SLURM jobs: parent Nextflow owns one worker allocation; EGAPx runs with local executor inside that allocation.

Failure detection: parent process can detect nonzero exit from EGAPx. Logs stay in the process workdir and can be published.

Resume state: EGAPx resume state is nested inside the parent workdir unless explicitly placed under `runs/<run_tag>/external/egapx/<backend_run_id>`. Nextflow `-resume` sees only the parent process hash, not individual EGAPx tasks.

Resource accounting: SLURM sees one large job. EGAPx internal resource use is not visible to SLURM except as aggregate usage.

Cancellation: canceling parent job cancels local EGAPx children if process group handling is correct.

Run-tag association: good if parent process writes a manifest and uses run-scoped external directory.

Output collection: straightforward if EGAPx output schema is stable.

Risk: large EGAPx runs may exceed one allocation or underutilize cluster scheduling. Nested Nextflow inside Nextflow can also fight over environment variables and `.nextflow` state unless carefully isolated.

Assessment: acceptable only as a controlled local-mode backend for dry-runs or small genomes.

## Pattern 2: Parent Nextflow Process Launching EGAPx With Its Own Executor

SLURM jobs: a Nextflow worker job submits another Nextflow workflow to SLURM.

Failure detection: parent may only know whether the launcher command returned, not whether all nested jobs completed unless it blocks and monitors correctly.

Resume state: two Nextflow cache/session systems exist. Parent `-resume` and child `-resume` are independent and can collide if cache directories are not isolated.

Logs: split between parent workdir, child Nextflow logs, and nested SLURM logs.

Resource accounting: parent worker appears idle while child SLURM jobs consume resources. Accounting and fair-share attribution become confusing.

Cancellation: canceling parent may not cancel child jobs unless explicit cleanup is implemented.

Run-tag association: possible but fragile.

Output collection: parent must wait for child completion and validate outputs.

Risk: unsafe nested scheduler ownership and orphaned jobs.

Assessment: not recommended for production.

## Pattern 3: Manifest Handoff Followed By Separately Launched EGAPx Workflow

SLURM jobs: EGAPx launcher owns all EGAPx jobs directly.

Failure detection: EGAPx launcher monitors its own workflow. gen_annot imports only completed outputs.

Resume state: EGAPx has independent run/cache/work directories and explicit backend run tags.

Logs: EGAPx logs live under its own run directory and are referenced in an import manifest.

Resource accounting: direct and transparent.

Cancellation: operator cancels EGAPx jobs through EGAPx launcher/run tag.

Run-tag association: maintained by input and output manifests containing `parent_run_tag`, `backend_run_tag`, `genome_id`, `assembly_run_tag`, and checksums.

Output collection: import process validates required products and writes gen_annot structural backend manifest rows.

Risk: requires one extra operator step or orchestration wrapper.

Assessment: preferred for EGAPx.

## Pattern 4: Parent Nextflow Process Running BRAKER4 Locally In One Allocation

SLURM jobs: parent Nextflow owns one worker allocation; Snakemake runs locally inside it.

Failure detection: parent detects Snakemake exit code.

Resume state: Snakemake state is nested under a parent workdir or run-scoped external directory. Parent Nextflow caching does not understand Snakemake rule-level state.

Logs: collectable if Snakemake workdir and logs are run-scoped and published/imported.

Resource accounting: one large SLURM allocation. Rule-level accounting is not visible to SLURM.

Cancellation: canceling parent job should stop local Snakemake process tree if shell handling is correct.

Run-tag association: good if explicit backend run directory is used.

Output collection: feasible if BRAKER4 output paths are manifest-driven.

Risk: BRAKER4 can be resource-intensive; local mode may not match production scale.

Assessment: acceptable as dry-run/smoke mode or tightly constrained local backend mode.

## Pattern 5: Parent Nextflow Process Launching BRAKER4 With Its SLURM Executor

SLURM jobs: a Nextflow worker job launches Snakemake, which submits SLURM jobs.

Failure detection: parent must block until Snakemake finishes and must propagate failure. If the parent worker dies, nested jobs may continue.

Resume state: Nextflow and Snakemake maintain independent state. Parent process cache may incorrectly consider the launcher successful or failed without rule-level insight.

Logs: split across Nextflow worker logs, Snakemake logs, and nested SLURM logs.

Resource accounting: nested jobs are not children in a way Nextflow can manage.

Cancellation: high risk of orphaned Snakemake-submitted jobs.

Run-tag association: possible only if the launcher injects run tags into Snakemake profiles and log paths.

Output collection: parent must monitor and validate final products.

Risk: unsafe nested scheduler ownership.

Assessment: not recommended for production.

## Pattern 6: Manifest Handoff Followed By Separately Launched BRAKER4 Workflow

SLURM jobs: BRAKER4/Snakemake launcher owns all Snakemake jobs directly.

Failure detection: Snakemake handles rule failures and exit status. gen_annot import only validates completed outputs.

Resume state: Snakemake resume state belongs to the BRAKER4 run.

Logs: backend logs are organized under `runs/<backend_run_tag>/` or a backend-specific run root and referenced by manifest.

Resource accounting: direct SLURM accounting for Snakemake executor jobs.

Cancellation: operator cancels Snakemake workflow or associated SLURM jobs with backend run tag.

Run-tag association: durable manifests link parent assembly/repeat run tags to backend run tags.

Output collection: import-completed-results mode validates GFF3/GTF/protein/CDS/transcripts/logs and writes backend manifest rows.

Risk: extra handoff orchestration required.

Assessment: preferred for BRAKER4.

## Pattern 7: Importing Already Completed Backend Results

SLURM jobs: none inside gen_annot import. Backend execution is external.

Failure detection: import validates presence, size, optional checksums, and parsability of completed products.

Resume state: import is a normal Nextflow process or workflow with deterministic inputs.

Logs: imported by path reference or copied/symlinked to run-scoped results.

Resource accounting: import is lightweight.

Cancellation: no backend jobs to cancel.

Run-tag association: explicit fields in import manifest.

Output collection: safest if manifest schema is strict.

Risk: does not itself run EGAPx/BRAKER4; operator must maintain backend provenance.

Assessment: should be implemented early because it allows integration without committing to execution architecture.

## Preferred Designs

EGAPx preferred:

```text
gen_annot writes egapx_input_manifest.tsv
-> external EGAPx launcher runs EGAPx with isolated Nextflow cache/work/logs
-> egapx_outputs.tsv records completed products
-> gen_annot IMPORT_ANNOTATION_BACKEND validates and publishes/imports EGAPx rows
```

EGAPx fallback:

```text
single parent allocation with EGAPx local executor, only for documented local mode/dry-run
```

BRAKER4 preferred:

```text
gen_annot writes braker4_input_manifest.tsv
-> external BRAKER4/Snakemake launcher owns Snakemake SLURM executor
-> braker4_outputs.tsv records completed products
-> gen_annot IMPORT_ANNOTATION_BACKEND validates and publishes/imports BRAKER4 rows
```

BRAKER4 fallback:

```text
single parent allocation with Snakemake local executor, only for smoke/dry-run or if resource envelope is explicit
```

## Required Manifest Fields For External Backends

Input handoff should include:

```text
genome_id
species
parent_run_tag
assembly_run_tag
repeat_run_tag
assembly_stage
repeat_stage
genome_fasta
softmasked_fasta
evidence_manifest
rna_bam_manifest
protein_evidence_manifest
backend
requested_backend_version
created_at
notes
```

Output import should include:

```text
genome_id
species
parent_run_tag
backend
backend_run_tag
backend_version
stage
artifact
path
size_bytes
sha256
is_final
created_at
source_manifest
log_path
notes
```

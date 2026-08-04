# Minimal Patch Plan

No code patches are provided in this audit. This is an ordered implementation plan.

## Patch 1: Freeze Compatibility Contracts

Files modified:

- `docs/ENTRYPOINTS.md`
- new compatibility docs under `docs/` or `planning/`

Files created:

- optional `docs/OUTPUT_CONTRACTS.md`

Behavior changed:

- None.

Behavior preserved:

- All process names, output paths, manifests, run scoping, and wrapper commands.

Test required:

- `bash -n Run_nf_gen-annot.sh`
- Nextflow config parse/static validation if available.

## Patch 2: Polish Strategy Alias Layer

Files modified:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- `docs/ENTRYPOINTS.md`

Files created:

- None.

Behavior changed:

- Add canonical strategy names `medaka`, `racon`, `dorado`.
- Preserve old aliases `medaka_only`, `racon_only`, `racon_medaka`, `none`.
- Do not change default yet if assembly tests are still running.

Behavior preserved:

- Existing strategies and comparison run commands.
- Racon process and output names.
- Medaka `consensus.fasta`.

Test required:

- Static syntax.
- Stub/preview for all old and new strategy values.
- Confirm old `assembly_outputs.tsv` rows remain schema-compatible.

## Patch 3: Medaka-Only Default Switch

Files modified:

- `nextflow.config`
- possibly `main.nf` comments/defaults
- `docs/ENTRYPOINTS.md`
- `scripts/parallel_assembly_testing.sh` only if examples need updating, not to remove old tests

Files created:

- None.

Behavior changed:

- Default primary Flye path becomes purge_dups -> Medaka.
- Racon disabled by default.

Behavior preserved:

- `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=1` reproduces old default.
- Current output paths for Racon when selected.

Test required:

- Medaka-only assembly smoke.
- Legacy Racon+Medaka smoke.
- Manifest comparison for old aliases.

## Patch 4: Dorado Polish Skeleton As Experimental Backend

Files modified:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- `docs/ENTRYPOINTS.md`

Files created:

- optional docs for Dorado backend

Behavior changed:

- Add `POLISH_STRATEGY=dorado`.
- Add Dorado params for image/bin/model/options.
- Publish Dorado evidence under a distinct stage directory.

Behavior preserved:

- Medaka and Racon paths.
- No production default switch to Dorado.

Test required:

- Static checks.
- Dorado dry-run/preflight only.
- Ensure `none`, `medaka`, `racon`, `racon_medaka` still resolve.

## Patch 5: Annotation Backend Manifest And Import Mode

Files modified:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- `docs/ENTRYPOINTS.md`

Files created:

- optional example manifests under `manifests/examples/`

Behavior changed:

- Add backend-neutral `annotation_backend_outputs.tsv`.
- Add import-completed-results mode.
- Add backend selection params without changing BRAKER3 default behavior.

Behavior preserved:

- Existing `structural_annotation_outputs.tsv`.
- Existing BRAKER3 process and stage.
- Explicit `ENTRY_GFF3/GTF/PROTEIN_FASTA/CDS_FASTA`.

Test required:

- Import manifest validation tests.
- Functional annotation from imported backend.
- Existing BRAKER3 handoff still resolves.

## Patch 6: Liftoff Backend

Files modified:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- docs

Files created:

- Liftoff input/output manifest examples.

Behavior changed:

- Add Liftoff as backend track for old annotation projection.

Behavior preserved:

- No canonical selection.
- Existing structural/functional handoffs.

Test required:

- Liftoff dry-run or tiny fixture.
- Import and functional selection by backend.

## Patch 7: EGAPx Handoff Launcher

Files modified:

- `Run_nf_gen-annot.sh`
- docs
- possibly new standalone wrapper

Files created:

- `scripts/run_egapx_backend.sh` or similar
- EGAPx input/output manifest templates

Behavior changed:

- Generate EGAPx handoff manifest.
- Optionally launch external EGAPx workflow outside parent Nextflow.
- Import completed EGAPx outputs.

Behavior preserved:

- Parent gen_annot does not launch nested SLURM EGAPx jobs from a worker process.

Test required:

- EGAPx dry-run with local/no-submit mode if available.
- Import completed mock EGAPx outputs.

## Patch 8: BRAKER4 Handoff Launcher

Files modified:

- `Run_nf_gen-annot.sh`
- docs
- possibly new standalone wrapper

Files created:

- `scripts/run_braker4_backend.sh` or similar
- BRAKER4 input/output manifest templates

Behavior changed:

- Generate BRAKER4 handoff manifest.
- External launcher owns Snakemake and SLURM executor.
- Import completed BRAKER4 outputs.

Behavior preserved:

- Parent gen_annot does not launch nested Snakemake SLURM jobs from a worker process.
- BRAKER3 remains available.

Test required:

- BRAKER4 dry-run.
- Import completed mock BRAKER4 outputs.

## Patch 9: Backend-Aware Functional Annotation

Files modified:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- docs

Files created:

- backend-aware functional manifest examples

Behavior changed:

- Functional annotation can run for selected backend(s).
- dsx-specific reporting becomes optional/specialized.

Behavior preserved:

- Existing functional manifest mode.
- Existing Zerene phase 3 report when required inputs are present.

Test required:

- Functional phase 1 from old manifest.
- Functional phase 1 from backend manifest.
- EggNOG subset run from backend-selected proteins.

## Patch 10: Reconciliation Placeholder

Files modified:

- docs and possibly `main.nf` entry wiring

Files created:

- reconciliation manifest schema

Behavior changed:

- Add explicit stage for future canonical/reconciled outputs without implementing reconciliation.

Behavior preserved:

- No backend becomes canonical by default.

Test required:

- Manifest validation only.

# Nextflow Entry Points

The default no-`-entry` launch still runs the full pipeline through the default workflow, which calls `FULL`.

Use `ENTRY=<name>` with `Run_nf_gen-annot.sh`, or pass `-entry <name>` directly to Nextflow.

## Compatibility Baseline

The pre-modernization compatibility baseline is frozen in [OUTPUT_CONTRACTS.md](OUTPUT_CONTRACTS.md). The current entrypoints, wrapper variables, manifest schemas, stage names, and output filenames are treated as compatibility contracts for subsequent modernization patches.

Modernization will proceed through compatibility-preserving patches. EGAPx and BRAKER4 are planned as external handoff/import backends rather than nested scheduler launches from ordinary parent workflow worker jobs. This patch changes no runtime behavior.

## Handoff Manifests

Generated handoff manifests are written under the project-root `manifests/` directory:

```text
manifests/runs/<run_tag>/assembly_outputs.tsv
manifests/runs/<run_tag>/repeat_outputs.tsv
manifests/runs/<run_tag>/structural_annotation_outputs.tsv
```

Durable result outputs are namespaced by run:

```text
results/<run_tag>/<genome_id>/
runs/<run_tag>/work/
runs/<run_tag>/.nextflow/
runs/<run_tag>/logs/
runs/<run_tag>/trace.txt
runs/<run_tag>/report.html
runs/<run_tag>/timeline.html
runs/<run_tag>/effective_params.json
runs/<run_tag>/launch_metadata.tsv
```

Fresh wrapper launches generate `RUN_TAG=YYYYMMDD_HHMMSS_<SLURM_JOB_ID-or-local>` when `RUN_TAG` is omitted. For concurrent parameterized launches, set `CONCURRENT_RUN=true` and provide an explicit unique `RUN_TAG`. If `runs/<run_tag>/` already exists, the wrapper fails unless `RESUME=true`.

The wrapper keeps `NXF_HOME` shared, but isolates Nextflow session caches per run by exporting:

```text
NXF_CACHE_DIR=runs/<run_tag>/.nextflow
NXF_WORK=runs/<run_tag>/work
```

`RESUME=true,RUN_TAG=<run_tag>` reuses the same run-specific cache and work directory. `RESUME_SESSION_ID=<session_id>` can be supplied to invoke `-resume <session_id>` explicitly. Runs created before this cache isolation used the shared launch-directory `.nextflow/cache`; treat those as legacy and do not resume them through the new per-run cache unless an explicit legacy session ID is supplied and the operator has verified the intended session.

Each launcher also creates a nonblocking controller lock at `runs/<run_tag>/controller.lock/`. A second launcher using the same `RUN_TAG` exits with an error while the lock is held.

Resolution precedence for downstream entries is:

```text
explicit ENTRY_* path override
> ENTRY_GENOME_ID plus optional ENTRY_RUN_TAG/stage lookup
> one unique is_final=true row
```

When `ENTRY_RUN_TAG` is supplied, downstream entries default to `manifests/runs/<ENTRY_RUN_TAG>/...`. When `ENTRY_RUN_TAG` is absent, downstream entries search `manifests/runs/*/...` and proceed only when the lookup resolves to exactly one matching final row. Lookups fail on missing manifests, missing rows, duplicate/ambiguous rows, incomplete structural handoff sets, or nonexistent resolved paths.

## FULL

Runs the current full pipeline behavior using existing manifests and run toggles. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run. When unset, all eligible genomesheet rows are run.

Required inputs: existing `genomesheet`, `annotationsheet`, and functional manifest inputs as required by enabled branches.

Primary outputs: existing `results/<run_tag>/<genome_id>/` assembly, repeat, structural annotation, functional annotation, and `results/<run_tag>/90_reports/` paths, plus generated handoff manifests.

Examples:

```bash
sbatch Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,RESUME=true Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,RESUME=true,RESUME_SESSION_ID=<session_id> Run_nf_gen-annot.sh
```

## READ_QC

Runs ONT read QC only from `params.genomesheet`. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run.

Required inputs: `params.genomesheet` with `ont_pass_glob` values.

Primary outputs:

```text
results/<run_tag>/<genome_id>/01_read_qc/
```

Example:

```bash
sbatch --export=ALL,RUN_TAG=<run_tag>,ENTRY=READ_QC,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
```

## ASSEMBLY

Runs read input through Flye, optional purge_dups, configurable polishing, assembly QC, stage QC, and final read-mapping QC according to existing assembly toggles. Flye and hifiasm behavior is unchanged. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run.

Required inputs: `params.genomesheet` with ONT reads and genome metadata.

Assembly candidate controls:

```text
RUN_HIFIASM_ONT=true|false
```

`RUN_HIFIASM_ONT=true` is the branch default. hifiasm-ONT runs independently from the same ONT reads, is evaluated as a candidate, and is not passed through purge_dups, Racon, or Medaka. It does not replace the Flye-derived final assembly.

Polishing controls:

```text
POLISH_STRATEGY=racon_medaka|medaka_only|medaka|racon_only|racon|none|dorado
RACON_ROUNDS=<non-negative integer>
MEDAKA_MODEL=auto|<explicit model>
MEDAKA_IMG=<Medaka Singularity image>
```

Defaults preserve the existing behavior: `polish_strategy=racon_medaka`, `racon_rounds=1`, and `medaka_model=auto`. With `medaka_model=auto`, the workflow resolves the model from the input reads and records the selected model in `assembly_stages/04_medaka/selected_model.txt`. Explicit models are passed to Medaka with `-m`.

Polishing strategy values:

| User value | Effective behavior | Status |
| --- | --- | --- |
| `racon_medaka` | Racon then Medaka | legacy/current |
| `medaka_only` | Medaka directly after purge_dups | legacy/current |
| `medaka` | alias of `medaka_only` | new alias |
| `racon_only` | Racon only | legacy/current |
| `racon` | alias of `racon_only` | new alias |
| `none` | no external polishing after purge_dups | legacy/current |
| `dorado` | no execution; reserved for Patch 4 | reserved |

The default is still `racon_medaka`; Patch 3, not Patch 2, will consider changing it. Existing comparison commands remain valid. Aliases do not change filenames, stage names, final assembly selection, or manifest schemas. `POLISH_STRATEGY=dorado` intentionally fails until the Dorado backend is implemented.

Primary outputs:

```text
results/<run_tag>/<genome_id>/01_read_qc/
results/<run_tag>/<genome_id>/02_assembly_flye/
results/<run_tag>/<genome_id>/03_purge_dups/
results/<run_tag>/<genome_id>/04_polish_racon/
results/<run_tag>/<genome_id>/05_polish_medaka/
results/<run_tag>/<genome_id>/06_assembly_qc/
results/<run_tag>/<genome_id>/assembly_stages/
results/<run_tag>/<genome_id>/assembly_stages/01b_hifiasm_ont/
results/<run_tag>/<genome_id>/assembly_candidate_comparison.tsv
manifests/runs/<run_tag>/assembly_outputs.tsv
```

Examples:

```bash
sbatch --export=ALL,RUN_TAG=<run_tag>,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id>,RUN_HIFIASM_ONT=false Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id>,POLISH_STRATEGY=medaka_only,MEDAKA_MODEL=auto Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<run_tag>,CONCURRENT_RUN=true,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id>,POLISH_STRATEGY=racon_only,RACON_ROUNDS=2 Run_nf_gen-annot.sh
```

## ASSEMBLY_QC

Runs assembly QC and, when `run_mapping_qc=true`, final ONT read-mapping QC on an existing assembly. This entry does not rerun assembly, purging, or polishing.

Inputs:

```text
ENTRY_GENOME_FASTA=<existing FASTA>
ENTRY_GENOME_ID=<genome id>
```

or resolve from `ENTRY_ASSEMBLY_MANIFEST` using:

```text
ENTRY_GENOME_ID=<genome id>
ENTRY_RUN_TAG=<run tag>
ENTRY_ASSEMBLY_STAGE=<stage>
```

Primary outputs:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/
results/<run_tag>/<genome_id>/assembly_stages/05_assembly_qc/
results/<run_tag>/<genome_id>/assembly_stages/06_mapping_qc/
```

Examples:

```bash
sbatch --export=ALL,RUN_TAG=<qc_run_tag>,ENTRY=ASSEMBLY_QC,ENTRY_GENOME_ID=<genome_id>,ENTRY_RUN_TAG=<assembly_run_tag>,ENTRY_ASSEMBLY_STAGE=final_assembly Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<qc_run_tag>,ENTRY=ASSEMBLY_QC,ENTRY_GENOME_ID=<genome_id>,ENTRY_GENOME_FASTA=/path/to/final_assembly.fasta Run_nf_gen-annot.sh
```

## REPEAT_ANNOTATION

Runs EDTA and RepeatMasker on an existing assembly FASTA. This entry does not rerun assembly or assembly QC.

Inputs use the same resolution controls as `ASSEMBLY_QC`: explicit `ENTRY_GENOME_FASTA`, or `ENTRY_ASSEMBLY_MANIFEST` lookup with optional `ENTRY_RUN_TAG` and `ENTRY_ASSEMBLY_STAGE`.

Primary outputs:

```text
results/<run_tag>/<genome_id>/07_edta/
results/<run_tag>/<genome_id>/08_repeatmasker/
manifests/runs/<run_tag>/repeat_outputs.tsv
```

Example:

```bash
sbatch --export=ALL,RUN_TAG=<repeat_run_tag>,ENTRY=REPEAT_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_RUN_TAG=<assembly_run_tag>,ENTRY_ASSEMBLY_STAGE=final_assembly Run_nf_gen-annot.sh
```

## STRUCTURAL_ANNOTATION

Runs structural annotation evidence preparation and BRAKER/bundle steps on an existing masked genome FASTA. This entry does not rerun assembly or repeat annotation.

Inputs:

```text
ENTRY_GENOME_FASTA=<existing masked genome FASTA>
ENTRY_GENOME_ID=<genome id matching annotationsheet rows>
```

or resolve from `ENTRY_REPEAT_MANIFEST` using:

```text
ENTRY_GENOME_ID=<genome id>
ENTRY_RUN_TAG=<run tag>
ENTRY_REPEAT_STAGE=<stage>
```

Primary outputs:

```text
results/<run_tag>/<genome_id>/20_annotation/
manifests/runs/<run_tag>/structural_annotation_outputs.tsv
```

Example:

```bash
sbatch --export=ALL,RUN_TAG=<annotation_run_tag>,ENTRY=STRUCTURAL_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_RUN_TAG=<repeat_run_tag>,ENTRY_REPEAT_STAGE=repeatmasker_softmasked Run_nf_gen-annot.sh
```

## FUNCTIONAL_ANNOTATION

Runs functional annotation phases from `params.functional_annotationsheet`, or resolves structural products from `ENTRY_STRUCTURAL_MANIFEST` when handoff selectors are supplied. This entry does not rerun genome assembly, repeat annotation, or structural annotation.

Structural handoff controls:

```text
ENTRY_GENOME_ID=<genome id>
ENTRY_RUN_TAG=<run tag>
ENTRY_ANNOTATION_STAGE=<stage>
ENTRY_STRUCTURAL_MANIFEST=/path/to/structural_annotation_outputs.tsv
```

Explicit annotation product overrides:

```text
ENTRY_GFF3=/path/to/annotation.gff3
ENTRY_GTF=/path/to/annotation.gtf
ENTRY_PROTEIN_FASTA=/path/to/proteins.faa
ENTRY_CDS_FASTA=/path/to/cds.fa
ENTRY_GENOME_ID=<genome id>
```

Primary outputs:

```text
results/80_functional_annotation/
```

Examples:

```bash
sbatch --export=ALL,RUN_TAG=<functional_run_tag>,ENTRY=FUNCTIONAL_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_RUN_TAG=<annotation_run_tag>,ENTRY_ANNOTATION_STAGE=braker3,RUN_FUNCTIONAL_PHASE1=false,RUN_FUNCTIONAL_EGGNOG=true Run_nf_gen-annot.sh
sbatch --export=ALL,RUN_TAG=<functional_run_tag>,ENTRY=FUNCTIONAL_ANNOTATION,RUN_FUNCTIONAL_PHASE1=true Run_nf_gen-annot.sh
```

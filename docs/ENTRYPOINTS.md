# Nextflow Entry Points

The default no-`-entry` launch still runs the full pipeline through the default workflow, which calls `FULL`.

Use `ENTRY=<name>` with `Run_nf_gen-annot.sh`, or pass `-entry <name>` directly to Nextflow.

## Handoff Manifests

Generated handoff manifests are written under the project-root `manifests/` directory:

```text
manifests/assembly_outputs.tsv
manifests/repeat_outputs.tsv
manifests/structural_annotation_outputs.tsv
```

Resolution precedence for downstream entries is:

```text
explicit ENTRY_* path override
> ENTRY_GENOME_ID plus optional ENTRY_RUN_TAG/stage lookup
> one unique is_final=true row
```

Lookups fail on missing manifests, missing rows, duplicate/ambiguous rows, incomplete structural handoff sets, or nonexistent resolved paths.

## FULL

Runs the current full pipeline behavior using existing manifests and run toggles. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run. When unset, all eligible genomesheet rows are run.

Required inputs: existing `genomesheet`, `annotationsheet`, and functional manifest inputs as required by enabled branches.

Primary outputs: existing `results/<genome_id>/` assembly, repeat, structural annotation, functional annotation, and `results/90_reports/` paths, plus generated handoff manifests.

Examples:

```bash
sbatch Run_nf_gen-annot.sh
sbatch --export=ALL,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
```

## READ_QC

Runs ONT read QC only from `params.genomesheet`. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run.

Required inputs: `params.genomesheet` with `ont_pass_glob` values.

Primary outputs:

```text
results/<genome_id>/01_read_qc/
```

Example:

```bash
sbatch --export=ALL,ENTRY=READ_QC,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
```

## ASSEMBLY

Runs read input through Flye, optional purge_dups, configurable polishing, assembly QC, stage QC, and final read-mapping QC according to existing assembly toggles. Flye and hifiasm behavior is unchanged. `ENTRY_GENOME_ID` is optional; when set, only that genomesheet row is run.

Required inputs: `params.genomesheet` with ONT reads and genome metadata.

Polishing controls:

```text
POLISH_STRATEGY=racon_medaka|medaka_only|racon_only|none
RACON_ROUNDS=<non-negative integer>
MEDAKA_MODEL=auto|<explicit model>
MEDAKA_IMG=<Medaka Singularity image>
```

Defaults preserve the existing behavior: `polish_strategy=racon_medaka`, `racon_rounds=1`, and `medaka_model=auto`. With `medaka_model=auto`, the workflow resolves the model from the input reads and records the selected model in `assembly_stages/04_medaka/selected_model.txt`. Explicit models are passed to Medaka with `-m`.

Primary outputs:

```text
results/<genome_id>/01_read_qc/
results/<genome_id>/02_assembly_flye/
results/<genome_id>/03_purge_dups/
results/<genome_id>/04_polish_racon/
results/<genome_id>/05_polish_medaka/
results/<genome_id>/06_assembly_qc/
results/<genome_id>/assembly_stages/
manifests/assembly_outputs.tsv
```

Examples:

```bash
sbatch --export=ALL,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id> Run_nf_gen-annot.sh
sbatch --export=ALL,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id>,POLISH_STRATEGY=medaka_only,MEDAKA_MODEL=auto Run_nf_gen-annot.sh
sbatch --export=ALL,ENTRY=ASSEMBLY,ENTRY_GENOME_ID=<genome_id>,POLISH_STRATEGY=racon_only,RACON_ROUNDS=2 Run_nf_gen-annot.sh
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
results/<genome_id>/06_assembly_qc/
results/<genome_id>/assembly_stages/05_assembly_qc/
results/<genome_id>/assembly_stages/06_mapping_qc/
```

Examples:

```bash
sbatch --export=ALL,ENTRY=ASSEMBLY_QC,ENTRY_GENOME_ID=<genome_id>,ENTRY_ASSEMBLY_STAGE=final_assembly Run_nf_gen-annot.sh
sbatch --export=ALL,ENTRY=ASSEMBLY_QC,ENTRY_GENOME_ID=<genome_id>,ENTRY_GENOME_FASTA=/path/to/final_assembly.fasta Run_nf_gen-annot.sh
```

## REPEAT_ANNOTATION

Runs EDTA and RepeatMasker on an existing assembly FASTA. This entry does not rerun assembly or assembly QC.

Inputs use the same resolution controls as `ASSEMBLY_QC`: explicit `ENTRY_GENOME_FASTA`, or `ENTRY_ASSEMBLY_MANIFEST` lookup with optional `ENTRY_RUN_TAG` and `ENTRY_ASSEMBLY_STAGE`.

Primary outputs:

```text
results/<genome_id>/07_edta/
results/<genome_id>/08_repeatmasker/
manifests/repeat_outputs.tsv
```

Example:

```bash
sbatch --export=ALL,ENTRY=REPEAT_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_ASSEMBLY_STAGE=final_assembly Run_nf_gen-annot.sh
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
results/<genome_id>/20_annotation/
manifests/structural_annotation_outputs.tsv
```

Example:

```bash
sbatch --export=ALL,ENTRY=STRUCTURAL_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_REPEAT_STAGE=repeatmasker_softmasked Run_nf_gen-annot.sh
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
sbatch --export=ALL,ENTRY=FUNCTIONAL_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_ANNOTATION_STAGE=braker3,RUN_FUNCTIONAL_PHASE1=false,RUN_FUNCTIONAL_EGGNOG=true Run_nf_gen-annot.sh
sbatch --export=ALL,ENTRY=FUNCTIONAL_ANNOTATION,RUN_FUNCTIONAL_PHASE1=true Run_nf_gen-annot.sh
```

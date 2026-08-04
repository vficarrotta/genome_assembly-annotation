# Channel And Output Contracts

## Shared Metadata

Genome metadata comes from `manifests/genomesheet.tsv` and is carried as a Groovy map. Observed fields include:

- `id`
- `species`
- `genome_size`
- `sex`
- `ref_fasta`
- `notes`

Most assembly channels use tuple position 0 as `meta`. Joins use `by:0`, so `meta` object equality is part of the channel contract. Refactoring should avoid replacing metadata maps with incompatible objects midstream.

Annotation metadata comes from `manifests/annotationsheet.tsv` and is carried as `ameta`. Observed or expected fields include:

- `evidence_type`
- `sample_id`
- `transcripts_fasta`
- `flnc_bam`
- `proteins_faa`
- `rnaseq_r1`
- `rnaseq_r2`
- `run_annotation`
- `tissue`
- `developmental_stage`
- `sex`
- `read_layout`
- `strandedness`
- `platform`

Functional metadata is read from `params.functional_annotationsheet` or synthesized from explicit structural handoff paths. Required functional columns include `species`, `assembly_name`, `genome_fasta`, `gff3`, `gtf`, `protein_fasta`, `cds_fasta`, and several optional/required dsx fields for phase 3.

## Assembly Contracts

### Flye

Input:

```groovy
tuple val(meta), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("flye/assembly.fasta")
tuple val(meta), path("assembly_evidence/*")
```

Published locations:

```text
results/<run_tag>/<genome_id>/02_assembly_flye/
results/<run_tag>/<genome_id>/assembly_stages/01_flye/
```

Downstream assumptions:

- `assembly.fasta` is the Flye stage FASTA.
- `assembly_evidence` contains `assembly.fasta`, `command.sh`, `flye.log`, `assembly_info.txt`, graph files when produced, `tool_versions.tsv`, and `<genome_id>.01_flye.artifacts.tsv`.
- Assembly handoff maps stage `flye` to `02_assembly_flye/assembly.fasta`.

### hifiasm-ONT

Input:

```groovy
tuple val(meta), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("<genome_id>.hifiasm_ont.primary.fa")
tuple val(meta), path("hifiasm_out")
tuple val(meta), path("assembly_evidence/*")
```

Published locations:

```text
results/<run_tag>/<genome_id>/02_assembly_hifiasm_ont/
results/<run_tag>/<genome_id>/assembly_stages/01b_hifiasm_ont/
```

Downstream assumptions:

- Primary GFA name is `<genome_id>.hifiasm_ont.bp.p_ctg.gfa`.
- FASTA is extracted from GFA `S` records.
- Manifest stage is `hifiasm_primary`.
- `is_final=false`.
- hifiasm is excluded from purge_dups, Racon, Medaka, and final assembly selection.

### purge_dups

Input:

```groovy
tuple val(meta), path(contigs), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("purged/purged.fa")
tuple val(meta), path("assembly_evidence/*")
```

Published locations:

```text
results/<run_tag>/<genome_id>/03_purge_dups/
results/<run_tag>/<genome_id>/assembly_stages/02_purge_dups/
```

Downstream assumptions:

- Stage name is `purged`.
- Final purged FASTA is `purged.fa`.
- Optional haplotig FASTA is `hap.fa`.
- Evidence includes `PB.stat`, `PB.base.cov`, `cutoffs`, `calcuts.stderr`, `dups.bed`, `purged.fa`, optional `hap.fa`, and tool versions.

### Racon

Input:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("racon/racon.fasta")
tuple val(meta), path("assembly_evidence/*")
path("racon_round_manifest_fragment.tsv")
```

Published locations:

```text
results/<run_tag>/<genome_id>/04_polish_racon/
results/<run_tag>/<genome_id>/assembly_stages/03_racon/
```

Downstream assumptions:

- Stage name is `racon`.
- Final Racon FASTA is `racon.fasta`.
- Per-round FASTAs are named `racon_round_<n>.fasta`.
- Manifest rows for per-round FASTAs use stages derived from the file stem, e.g. `racon_round_1`.
- `racon_rounds=0` still emits `racon/racon.fasta` as a copy of input.

### Medaka

Input:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("medaka/consensus.fasta")
tuple val(meta), path("assembly_evidence/*")
```

Published locations:

```text
results/<run_tag>/<genome_id>/05_polish_medaka/
results/<run_tag>/<genome_id>/assembly_stages/04_medaka/
```

Downstream assumptions:

- Output FASTA is exactly `consensus.fasta`.
- Assembly handoff maps stage `medaka` to `05_polish_medaka/consensus.fasta`.
- `selected_model.txt` and `resolve_model.stderr` are provenance files.
- Medaka is invoked through Singularity with fixed bind list `/home,/scratch,/mmfs1,/tmp`.

Medaka model provenance should remain in:

```text
results/<run_tag>/<genome_id>/assembly_stages/04_medaka/selected_model.txt
results/<run_tag>/<genome_id>/assembly_stages/04_medaka/resolve_model.stderr
results/<run_tag>/<genome_id>/assembly_stages/04_medaka/tool_versions.tsv
```

The assembly output manifest does not currently record Medaka model. If model-level querying is needed, add a separate evidence/provenance manifest or optional columns only after checking compatibility.

### Assembly QC

Input:

```groovy
tuple val(meta), path(asm)
```

Output:

```groovy
tuple val(meta), path("qc")
tuple val(meta), path("assembly_evidence/*")
```

Key filenames:

- `qc/assembly.fasta`
- `qc/assembly_basic_stats.tsv`
- `qc/<genome_id>_assembly_basic_stats_mqc.tsv`
- optional `qc/quast`
- optional `qc/busco_<genome_id>`
- optional `qc/gc_by_contig.tsv`

Published locations:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/
results/<run_tag>/<genome_id>/assembly_stages/05_assembly_qc/
```

### Mapping QC

Input:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output:

```groovy
tuple val(meta), path("mapping_qc")
tuple val(meta), path("assembly_evidence/*")
```

Key filenames:

- `<genome_id>.final.fasta`
- `<genome_id>.reads_vs_final.primary.paf`
- `<genome_id>_final_read_mapping_stats_raw.tsv`
- `<genome_id>_final_read_mapping_stats_mqc.tsv`
- `command.sh`
- `minimap2.stderr`

Published locations:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/final_read_mapping/
results/<run_tag>/<genome_id>/assembly_stages/06_mapping_qc/
```

### Assembly Output Manifest

Schema:

```text
genome_id, species, run_tag, assembler, polish_strategy, stage, fasta_path, size_bytes, sha256, is_final, created_at
```

Important hardcoded stage-to-path mappings:

- `flye` -> `02_assembly_flye/assembly.fasta`
- `purged` -> `03_purge_dups/purged.fa`
- `racon` -> `04_polish_racon/racon.fasta`
- `medaka` -> `05_polish_medaka/consensus.fasta`
- `hifiasm_primary` -> `assembly_stages/01b_hifiasm_ont/<name>`
- `final_assembly` path is inferred from the final FASTA filename

This is one of the highest-risk contracts for Dorado and Medaka-only default changes.

## Repeat Contracts

`EDTA_REPEAT` emits:

```groovy
tuple val(meta), path("edta_out"), path("edta_manifest.tsv")
```

`REPEATMASKER_CUSTOM` emits:

```groovy
tuple val(meta), path("repeatmasker")
```

The softmasked FASTA is expected at:

```text
repeatmasker/<genome_id>.softmasked.fa
```

`REPEAT_OUTPUT_FRAGMENT` only scans top-level `*.fa*` inside the `repeatmasker` directory and marks filenames ending in `.softmasked.fa` as `is_final=true`.

Repeat handoff schema:

```text
genome_id, species, run_tag, stage, fasta_path, size_bytes, sha256, is_final, created_at
```

## Structural Annotation Contracts

`BRAKER3_RUN` input:

```groovy
tuple val(gmeta), path(genome_fa), path(rna_bams)
```

Output:

```groovy
tuple val(gmeta), path("braker3")
```

Published location:

```text
results/<run_tag>/<genome_id>/20_annotation/30_braker3/
```

`STRUCTURAL_OUTPUT_FRAGMENT` assumes the input is a BRAKER3 directory and searches recursively for:

- `gff3`: `braker.gff3`, `*.gff3`
- `gtf`: `braker.gtf`, `*.gtf`
- `protein_fasta`: `augustus.hints.aa`, `*.aa`, `*.faa`
- `cds_fasta`: `augustus.hints.codingseq`, `*.codingseq`, `*.cds`, `*.ffn`

Structural handoff schema:

```text
genome_id, species, run_tag, stage, artifact, path, size_bytes, sha256, is_final, created_at
```

Current structural manifest hardcodes:

- `stage=braker3`
- `is_final=true`
- published path under `20_annotation/30_braker3/braker3/<relative path>`

This design assumes one canonical structural backend and one complete output set.

## Functional Contracts

Functional annotation requires one complete set of:

```text
gff3, gtf, protein_fasta, cds_fasta
```

Explicit path handoff requires all four `ENTRY_GFF3`, `ENTRY_GTF`, `ENTRY_PROTEIN_FASTA`, and `ENTRY_CDS_FASTA`.

Manifest handoff groups structural rows by:

```text
genome_id, run_tag, stage
```

and requires exactly one complete set containing all four artifacts.

Functional manifest audit requires columns:

```text
species, assembly_name, genome_fasta, gff3, gtf, protein_fasta, cds_fasta,
functional_annotation_tsv, dsxA, dsxB, dsx_genomic_region,
dsx_protein_fasta, dsx_cds_fasta, manuscript_doi, source_url,
resource_role, notes
```

Functional phase 3 assumes dsx patch files exist for selected rows. That is not genome-generic.

## Entrypoint Resolution

Resolution precedence for downstream entries is:

```text
explicit ENTRY_* path override
> ENTRY_GENOME_ID plus optional ENTRY_RUN_TAG/stage lookup
> one unique is_final=true row
```

`ENTRY_RUN_TAG` defaults lookup to `manifests/runs/<ENTRY_RUN_TAG>/...`. If absent, handoff lookup scans `manifests/runs/*/...` and requires exactly one matching final row.

## Hardcoded Assumptions Found

- BRAKER3-specific directory `20_annotation/30_braker3`.
- Structural handoff stage fixed to `braker3`.
- Structural output artifact patterns are BRAKER/AUGUSTUS-specific.
- `polish_strategy` values are `racon_medaka`, `medaka_only`, `racon_only`, `none`.
- Medaka output is `medaka/consensus.fasta`.
- Assembly stages are `01_flye`, `01b_hifiasm_ont`, `02_purge_dups`, `03_racon`, `04_medaka`, `05_assembly_qc`, `06_mapping_qc`.
- Assembly manifest path inference is hardcoded to stage and filename.
- MultiQC infers samples from `06_assembly_qc`, `01_read_qc`, and known `*_mqc.tsv` suffixes.
- Functional phase 3 assumes one canonical GFF/GTF/protein/CDS set.
- Functional phase 3 has Zerene/dsx-specific requirements.
- Several processes assume direct `module load`.
- EggNOG assumes `source <venv>/bin/activate`.
- Container runs bind `/home`, `/scratch`, `/mmfs1`, and sometimes `/tools` and `/cm/shared/apps`.
- `nextflow.config` hardcodes `/scratch/vzf0010/gen_annot` runtime paths.

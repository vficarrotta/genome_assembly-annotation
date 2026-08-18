# Output Contracts

Purpose: this document freezes the public workflow, wrapper, manifest, tuple, filename, and publish-path contracts that later modernization patches must preserve unless they explicitly document a migration.

Baseline date: 2026-08-04

Branch context: `zces2-annotation-refactor`

This is the pre-modernization compatibility baseline for the current `gen_annot` pipeline. Later patches must explicitly document any intended departure from these contracts in the patch that changes behavior.

## 1. Run-Scoping Contract

The required run-scoped layout is:

```text
results/<run_tag>/<genome_id>/...
runs/<run_tag>/work/
runs/<run_tag>/.nextflow/
runs/<run_tag>/logs/
runs/<run_tag>/trace.txt
runs/<run_tag>/report.html
runs/<run_tag>/timeline.html
runs/<run_tag>/effective_params.json
runs/<run_tag>/launch_metadata.tsv
manifests/runs/<run_tag>/
```

`RUN_TAG` is the runtime namespace. Fresh wrapper launches generate `YYYYMMDD_HHMMSS_<SLURM_JOB_ID-or-local>` when `RUN_TAG` is omitted. `CONCURRENT_RUN=true` requires an explicit `RUN_TAG`. If `runs/<run_tag>/` already exists, the wrapper fails unless `RESUME=true`.

`NXF_HOME` remains shared and defaults to `/scratch/vzf0010/.nextflow`. `NXF_WORK` is run-specific and is set to `runs/<run_tag>/work`. `NXF_CACHE_DIR` is run-specific and is set to `runs/<run_tag>/.nextflow`. `RESUME=true,RUN_TAG=<run_tag>` reuses the same run-specific cache and work directory. `RESUME_SESSION_ID=<session_id>` changes the Nextflow command from bare `-resume` to `-resume <session_id>`.

The wrapper creates a nonblocking per-run controller lock at:

```text
runs/<run_tag>/controller.lock/
```

A second launcher using the same `RUN_TAG` exits clearly while that lock exists. The lock records `owner.tsv` and is removed by the launcher exit trap.

Current `nextflow.config` still contains hardcoded Easley runtime paths for reports and traces:

```text
/scratch/vzf0010/gen_annot/runs/${params.run_tag}/timeline.html
/scratch/vzf0010/gen_annot/runs/${params.run_tag}/report.html
/scratch/vzf0010/gen_annot/runs/${params.run_tag}/trace.txt
/scratch/vzf0010/gen_annot/runs/${params.run_tag}/dag.html
```

Patch 1 records that risk only. It does not normalize or change these paths.

## 2. Entrypoint Contract

Current named workflows are:

- `FULL`
- `READ_QC`
- `ASSEMBLY`
- `ASSEMBLY_QC`
- `REPEAT_ANNOTATION`
- `STRUCTURAL_ANNOTATION`
- `FUNCTIONAL_ANNOTATION`

The unnamed workflow invokes `FULL()`. No-`-entry` launches must remain supported.

Downstream input resolution precedence is:

```text
explicit ENTRY_* override
> ENTRY_GENOME_ID plus optional ENTRY_RUN_TAG or stage
> one unique is_final=true manifest row
```

Explicit path overrides include `ENTRY_GENOME_FASTA`, `ENTRY_GFF3`, `ENTRY_GTF`, `ENTRY_PROTEIN_FASTA`, and `ENTRY_CDS_FASTA`. Manifest selectors include `ENTRY_GENOME_ID`, `ENTRY_RUN_TAG`, `ENTRY_ASSEMBLY_STAGE`, `ENTRY_REPEAT_STAGE`, `ENTRY_ANNOTATION_STAGE`, `ENTRY_ASSEMBLY_MANIFEST`, `ENTRY_REPEAT_MANIFEST`, and `ENTRY_STRUCTURAL_MANIFEST`.

## 3. Metadata And Tuple Contract

Genome metadata is carried as `meta`, a Groovy map derived from `manifests/genomesheet.tsv`. Current genomesheet columns are:

```text
genome_id
species
ont_pass_glob
genome_size
sex
ref_fasta
notes
```

Observed `meta` fields include:

```text
id
species
genome_size
sex
ref_fasta
notes
```

Annotation metadata is carried as `ameta`, a map derived from `manifests/annotationsheet.tsv`. Current manifest columns are:

```text
genome_id
species
evidence_type
sample_id
transcripts_fasta
flnc_bam
proteins_faa
rnaseq_r1
rnaseq_r2
run_annotation
```

Observed or expected `ameta` fields include:

```text
evidence_type
sample_id
transcripts_fasta
flnc_bam
proteins_faa
rnaseq_r1
rnaseq_r2
run_annotation
tissue
developmental_stage
sex
read_layout
strandedness
platform
```

Tuple position zero is generally the metadata map. Joins commonly use `by:0`, so metadata object compatibility is part of the workflow contract. Later refactors must not silently replace metadata maps or reorder tuples.

## 4. Assembly Process Contracts

### `ASSEMBLE_FLYE`

Input tuple:

```groovy
tuple val(meta), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("flye/assembly.fasta")
tuple val(meta), path("assembly_evidence/*")
```

Required output filename: `flye/assembly.fasta`.

Publish locations:

```text
results/<run_tag>/<genome_id>/02_assembly_flye/
results/<run_tag>/<genome_id>/assembly_stages/01_flye/
```

Manifest stage: `flye`.

Downstream consumers: `PURGE_DUPS_SELF`, stage QC, assembly evidence manifest, assembly output manifest.

Compatibility-sensitive assumptions: Flye remains the primary assembler; `assembly.fasta` is the Flye stage FASTA; stage evidence may include `flye.log`, `assembly_info.txt`, and graph files.

### `HIFIASM_ONT_ASSEMBLE`

Input tuple:

```groovy
tuple val(meta), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("<genome_id>.hifiasm_ont.primary.fa")
tuple val(meta), path("hifiasm_out")
tuple val(meta), path("assembly_evidence/*")
```

Required output filename: `<genome_id>.hifiasm_ont.primary.fa`.

Publish locations:

```text
results/<run_tag>/<genome_id>/02_assembly_hifiasm_ont/
results/<run_tag>/<genome_id>/assembly_stages/01b_hifiasm_ont/
```

Manifest stage: `hifiasm_primary`.

Downstream consumers: `ASSEMBLY_STAGE_QC_HIFIASM`, `FINAL_READ_MAPPING_QC_HIFIASM`, `ASSEMBLY_CANDIDATE_COMPARISON`, `ASSEMBLY_OUTPUT_FRAGMENT`, `ASSEMBLY_EVIDENCE_MANIFEST`.

Compatibility-sensitive assumptions: hifiasm-ONT is an experimental candidate; it is not purged, polished, or selected as final; its manifest row remains `is_final=false`.

### `PURGE_DUPS_SELF`

Input tuple:

```groovy
tuple val(meta), path(contigs), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("purged/purged.fa")
tuple val(meta), path("assembly_evidence/*")
```

Required output filename: `purged/purged.fa`.

Publish locations:

```text
results/<run_tag>/<genome_id>/03_purge_dups/
results/<run_tag>/<genome_id>/assembly_stages/02_purge_dups/
```

Manifest stage: `purged`.

Downstream consumers: `POLISH_RACON`, `POLISH_MEDAKA`, `ASSEMBLY_QC_RUN`, `ASSEMBLY_STAGE_QC`, `ASSEMBLY_OUTPUT_FRAGMENT`.

Compatibility-sensitive assumptions: `calcuts` failure or empty cutoff file fails the process; optional `hap.fa` is evidence; `purged.fa` is the purged FASTA contract.

### `POLISH_RACON`

Input tuple:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("racon/racon.fasta")
tuple val(meta), path("assembly_evidence/*")
path("${meta.id}.racon_rounds.assembly_manifest_fragment.tsv")
```

Required output filenames:

```text
racon/racon.fasta
racon_round_<n>.fasta
```

Publish locations:

```text
results/<run_tag>/<genome_id>/04_polish_racon/
results/<run_tag>/<genome_id>/assembly_stages/03_racon/
```

Manifest stages: `racon` and per-round stages such as `racon_round_1`.

Downstream consumers: `POLISH_MEDAKA` for `racon_medaka`, QC for `racon_only`, `ASSEMBLY_OUTPUT_FRAGMENT`, `MERGE_ASSEMBLY_OUTPUTS`.

Compatibility-sensitive assumptions: Racon remains callable for legacy comparison runs. `racon_rounds=0` still emits `racon/racon.fasta` as an input copy.

### `POLISH_MEDAKA`

Input tuple:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("medaka/consensus.fasta")
tuple val(meta), path("assembly_evidence/*")
```

Required output filename: `medaka/consensus.fasta`.

Publish locations:

```text
results/<run_tag>/<genome_id>/05_polish_medaka/
results/<run_tag>/<genome_id>/assembly_stages/04_medaka/
```

Manifest stage: `medaka`.

Downstream consumers: `ASSEMBLY_QC_RUN`, `ASSEMBLY_STAGE_QC`, `FINAL_READ_MAPPING_QC`, `ASSEMBLY_OUTPUT_FRAGMENT`.

Compatibility-sensitive assumptions: the output filename is exactly `consensus.fasta`; Medaka model provenance is written to `selected_model.txt` and `resolve_model.stderr` in the Medaka stage evidence.

### `ASSEMBLY_QC_RUN`

Input tuple:

```groovy
tuple val(meta), path(asm)
```

Output tuples:

```groovy
tuple val(meta), path("qc")
tuple val(meta), path("assembly_evidence/*")
```

Required output filenames:

```text
qc/assembly.fasta
qc/assembly_basic_stats.tsv
qc/<genome_id>_assembly_basic_stats_mqc.tsv
```

Publish locations:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/
results/<run_tag>/<genome_id>/assembly_stages/05_assembly_qc/
```

Manifest stage: `05_assembly_qc` in the evidence manifest, not in `assembly_outputs.tsv`.

Downstream consumers: `MULTIQC_REPORT`, `ASSEMBLY_CANDIDATE_COMPARISON`, `ASSEMBLY_EVIDENCE_MANIFEST`.

Compatibility-sensitive assumptions: `assembly_basic_stats.tsv` remains a metric/value table; the `_mqc.tsv` file remains MultiQC-compatible.

### `ASSEMBLY_STAGE_QC`

Input tuple:

```groovy
tuple val(meta), val(stage), path(asm)
```

Output tuple:

```groovy
tuple val(meta), val(stage), path("stage_qc")
```

Required output filenames:

```text
stage_qc/<genome_id>_<stage>_assembly_stage_stats_raw.tsv
stage_qc/<genome_id>_<stage>_assembly_stage_stats_mqc.tsv
```

Publish location:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/stage_<stage>/
```

Manifest stage: stage names come from upstream values such as `flye`, `purged`, `racon`, and `medaka`.

Downstream consumers: `MULTIQC_REPORT`; hifiasm comparison uses the hifiasm-specific stage QC process.

Compatibility-sensitive assumptions: stage strings are part of filenames and publish paths.

### `FINAL_READ_MAPPING_QC`

Input tuple:

```groovy
tuple val(meta), path(asm), path(ont_reads)
```

Output tuples:

```groovy
tuple val(meta), path("mapping_qc")
tuple val(meta), path("assembly_evidence/*")
```

Required output filenames:

```text
<genome_id>_final_read_mapping_stats_raw.tsv
<genome_id>_final_read_mapping_stats_mqc.tsv
```

Publish locations:

```text
results/<run_tag>/<genome_id>/06_assembly_qc/final_read_mapping/
results/<run_tag>/<genome_id>/assembly_stages/06_mapping_qc/
```

Manifest stage: `06_mapping_qc` in the evidence manifest, not in `assembly_outputs.tsv`.

Downstream consumers: `MULTIQC_REPORT`, `ASSEMBLY_CANDIDATE_COMPARISON`, `ASSEMBLY_EVIDENCE_MANIFEST`.

Compatibility-sensitive assumptions: minimap2 maps ONT reads to the final Flye-derived assembly with `--secondary=no`.

### `ASSEMBLY_CANDIDATE_COMPARISON`

Input tuple:

```groovy
tuple val(meta), path(flye_qc), path(flye_mapping_qc), path(hifiasm_qc), path(hifiasm_mapping_qc)
```

Output tuple:

```groovy
tuple val(meta), path("assembly_candidate_comparison.tsv")
```

Required output filename: `assembly_candidate_comparison.tsv`.

Publish location:

```text
results/<run_tag>/<genome_id>/
```

Manifest stage: not applicable.

Downstream consumers: report inputs and manual assembly comparison review.

Compatibility-sensitive assumptions: candidates are `flye_final` and `hifiasm_primary`; no winner is selected.

### `ASSEMBLY_EVIDENCE_MANIFEST`

Input tuple:

```groovy
tuple val(meta), path(stage_manifests)
```

Output tuple:

```groovy
tuple val(meta), path("<genome_id>.assembly_artifacts.tsv")
```

Publish location:

```text
results/<run_tag>/<genome_id>/assembly_stages/
```

Manifest stage: aggregates per-stage artifact rows.

Downstream consumers: provenance review.

Compatibility-sensitive assumptions: per-stage artifact TSVs use columns `stage`, `artifact`, `relative_path`, `size`, `SHA256`, `tool`, `tool_version`.

### `ASSEMBLY_OUTPUT_FRAGMENT`

Input tuple:

```groovy
tuple val(meta), val(stage), path(fasta), val(is_final)
```

Output:

```groovy
path("${meta.id}.${stage}.assembly_manifest_fragment.tsv")
```

Publish location: none directly.

Manifest stages: `flye`, `purged`, `racon`, `medaka`, `hifiasm_primary`, `final_assembly`, and per-round Racon stages from `POLISH_RACON`.

Downstream consumers: `MERGE_ASSEMBLY_OUTPUTS`.

Compatibility-sensitive assumptions: stage-to-path mapping is hardcoded from stage and FASTA name.

### `MERGE_ASSEMBLY_OUTPUTS`

Input:

```groovy
path fragments
```

Output:

```groovy
path("assembly_outputs.tsv")
```

Publish location:

```text
manifests/runs/<run_tag>/assembly_outputs.tsv
```

Downstream consumers: `ASSEMBLY_QC`, `REPEAT_ANNOTATION`, other handoff resolution, provenance review.

Compatibility-sensitive assumptions: schema and row de-duplication key must remain stable unless a versioned migration is documented.

### Frozen Assembly Filenames And Stage Directories

These existing names are frozen:

```text
flye/assembly.fasta
purged/purged.fa
racon/racon.fasta
racon_round_<n>.fasta
medaka/consensus.fasta
<genome_id>.hifiasm_ont.primary.fa
qc/assembly_basic_stats.tsv
<genome_id>_final_read_mapping_stats_raw.tsv
<genome_id>_final_read_mapping_stats_mqc.tsv
```

These stage directories are frozen:

```text
assembly_stages/01_flye/
assembly_stages/01b_hifiasm_ont/
assembly_stages/02_purge_dups/
assembly_stages/03_racon/
assembly_stages/04_medaka/
assembly_stages/05_assembly_qc/
assembly_stages/06_mapping_qc/
```

Optional stages may be absent. Existing stages must not be renumbered merely because the default path changes.

## 5. Polishing Strategy Compatibility Contract

Currently accepted `polish_strategy` values are:

```text
racon_medaka
medaka_only
racon_only
none
medaka
racon
```

Current behavior:

| value | behavior |
| --- | --- |
| `racon_medaka` | Run Racon for `racon_rounds`, then run Medaka on the Racon output. |
| `medaka_only` | Skip Racon and run Medaka on the current assembly after Flye/purge_dups. |
| `medaka` | Compatibility-preserving alias of `medaka_only`; internally branches as `medaka_only`. |
| `racon_only` | Run Racon for `racon_rounds` and use `racon/racon.fasta` as the final polished assembly. |
| `racon` | Compatibility-preserving alias of `racon_only`; internally branches as `racon_only`. |
| `none` | Skip Racon and Medaka; use the current assembly after Flye/purge_dups as final. |
| `dorado` | Reserved non-runnable value in Patch 2; fails clearly until Dorado polish is implemented in Patch 4. |

Current default: `racon_medaka`.

Current `racon_rounds` default: `1`.

`racon_rounds=0` still produces `racon/racon.fasta` by copying `racon/input.fasta`.

Current comparison scripts rely on the old values. The old values remain protected indefinitely for reproducibility. Patch 2 adds `medaka` and `racon` as aliases without replacing `medaka_only` or `racon_only`.

The supplied value remains the public provenance value in existing logs, parameters, and manifest fields. The effective value is internal branch-selection state only. Patch 2 does not change any output contract, stage directory, output filename, final assembly selection, or manifest schema.

Protected comparison treatments:

| treatment | launcher parameters | protected behavior |
| --- | --- | --- |
| Medaka only plus hifiasm | `POLISH_STRATEGY=medaka_only,RUN_HIFIASM_ONT=true,MEDAKA_MODEL=auto` | Flye path skips Racon, runs Medaka, and hifiasm remains candidate-only. |
| Racon one round plus Medaka | `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=1,MEDAKA_MODEL=auto` | One Racon round feeds Medaka. |
| Racon two rounds plus Medaka | `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=2,MEDAKA_MODEL=auto` | Two Racon rounds feed Medaka. |
| Racon only one round | `POLISH_STRATEGY=racon_only,RACON_ROUNDS=1` | One Racon round becomes the Flye-derived final assembly. |
| No polishing | `POLISH_STRATEGY=none` | Purged, unpolished Flye-derived assembly becomes final. |

## 6. Assembly Manifest Contract

`assembly_outputs.tsv` schema:

```text
genome_id
species
run_tag
assembler
polish_strategy
stage
fasta_path
size_bytes
sha256
is_final
created_at
```

Current stage-to-path assumptions:

| stage | path assumption |
| --- | --- |
| `flye` | `results/<run_tag>/<genome_id>/02_assembly_flye/assembly.fasta` |
| `purged` | `results/<run_tag>/<genome_id>/03_purge_dups/purged.fa` |
| `racon` | `results/<run_tag>/<genome_id>/04_polish_racon/racon.fasta` |
| `medaka` | `results/<run_tag>/<genome_id>/05_polish_medaka/consensus.fasta` |
| `hifiasm_primary` | `results/<run_tag>/<genome_id>/assembly_stages/01b_hifiasm_ont/<name>` |
| `final_assembly` | inferred from the final FASTA filename: `assembly.fasta`, `purged.fa`, `racon.fasta`, `consensus.fasta`, or hifiasm-containing names. |

Do not reorder, rename, or remove existing columns without a versioned migration. hifiasm-ONT remains `is_final=false`. The Flye-derived final assembly remains the selected final path. New provenance should initially use a separate manifest or sidecar rather than silently extending strict readers.

## 7. Repeat Annotation Contract

### `EDTA_REPEAT`

Input tuple:

```groovy
tuple val(meta), path(asm)
```

Output tuple:

```groovy
tuple val(meta), path("edta_out"), path("edta_manifest.tsv")
```

Publish location:

```text
results/<run_tag>/<genome_id>/07_edta/
```

### `REPEATMASKER_CUSTOM`

Input tuple:

```groovy
tuple val(meta), path(asm), path(edta_dir)
```

Output tuple:

```groovy
tuple val(meta), path("repeatmasker")
```

Required soft-masked filename:

```text
<genome_id>.softmasked.fa
```

Publish location:

```text
results/<run_tag>/<genome_id>/08_repeatmasker/
```

### `REPEAT_OUTPUT_FRAGMENT`

Input tuple:

```groovy
tuple val(meta), path(repeat_dir)
```

Output:

```groovy
path("${meta.id}.repeatmasker.repeat_manifest_fragment.tsv")
```

Current behavior scans only top-level `*.fa*` files in the `repeatmasker` directory. Files ending in `.softmasked.fa` are assigned stage `repeatmasker_softmasked` and `is_final=true`; other FASTA-like files are assigned stage `repeatmasker`.

### `MERGE_REPEAT_OUTPUTS`

Input:

```groovy
path fragments
```

Output:

```groovy
path("repeat_outputs.tsv")
```

Publish location:

```text
manifests/runs/<run_tag>/repeat_outputs.tsv
```

`repeat_outputs.tsv` schema:

```text
genome_id
species
run_tag
stage
fasta_path
size_bytes
sha256
is_final
created_at
```

## 8. Structural Annotation Contract

The current structural graph is BRAKER3-centered evidence preparation:

```text
masked genome + annotationsheet
  -> Iso-Seq mapping/StringTie evidence
  -> RNA-seq QC/STAR/StringTie evidence
  -> optional miniprot protein evidence
  -> BRAKER3_RUN
  -> STRUCTURAL_OUTPUT_FRAGMENT
  -> MERGE_STRUCTURAL_OUTPUTS
  -> ANNOTATION_BUNDLE
```

RNA-seq BAM handling: `STAR_ALIGN_RNASEQ` emits `tuple val(gmeta), val(ameta), path(bam), path(bai), path(Log.final.out)`. `rna_bams_for_braker_ch` groups BAMs by genome id and passes them to `BRAKER3_RUN`.

Iso-Seq handling: `ISOSEQ_MAP_TRANSCRIPTS` maps transcript FASTA evidence to the genome, `ISOSEQ_STRINGTIE_SAMPLE` creates per-sample GTFs, and `ISOSEQ_MERGE_STRINGTIE` creates merged GTF and transcript FASTA evidence.

Protein evidence handling: `MINIPROT_ALIGN_PROTEINS` consumes genome FASTA and protein FASTA inputs from protein evidence rows and emits GFF and PAF evidence.

### `BRAKER3_RUN`

Input tuple:

```groovy
tuple val(gmeta), path(genome_fa), path(rna_bams)
```

Output tuple:

```groovy
tuple val(gmeta), path("braker3")
```

Frozen BRAKER3 publish location:

```text
results/<run_tag>/<genome_id>/20_annotation/30_braker3/
```

### `STRUCTURAL_OUTPUT_FRAGMENT`

Input tuple:

```groovy
tuple val(gmeta), path(braker_dir)
```

Output:

```groovy
path("${gmeta.id}.braker3.structural_manifest_fragment.tsv")
```

Current artifact discovery names and patterns:

```text
braker.gff3
braker.gtf
augustus.hints.aa
augustus.hints.codingseq
*.gff3
*.gtf
*.aa
*.faa
*.codingseq
*.cds
*.ffn
```

### `MERGE_STRUCTURAL_OUTPUTS`

Input:

```groovy
path fragments
```

Output:

```groovy
path("structural_annotation_outputs.tsv")
```

Publish location:

```text
manifests/runs/<run_tag>/structural_annotation_outputs.tsv
```

Existing `structural_annotation_outputs.tsv` schema:

```text
genome_id
species
run_tag
stage
artifact
path
size_bytes
sha256
is_final
created_at
```

Existing BRAKER3 rows use `stage=braker3`. Patch 1 does not generalize or replace that manifest. Future multi-backend support must use a new backend-neutral manifest before changing the legacy manifest. No new backend is canonical merely because it exists.

### `ANNOTATION_BUNDLE`

Input tuple:

```groovy
tuple val(gmeta), path(genome_fa), path(evidence_files)
```

Output tuple:

```groovy
tuple val(gmeta), path("bundle")
```

Publish location:

```text
results/<run_tag>/<genome_id>/20_annotation/99_bundle/
```

## 9. Functional Annotation Contract

Functional annotation requires one complete artifact set:

```text
gff3
gtf
protein_fasta
cds_fasta
```

Explicit functional entry handoff requires all of:

```text
ENTRY_GFF3
ENTRY_GTF
ENTRY_PROTEIN_FASTA
ENTRY_CDS_FASTA
ENTRY_GENOME_ID
```

Structural manifest handoff groups rows by:

```text
genome_id
run_tag
stage
```

Resolution requires exactly one complete selected set containing `gff3`, `gtf`, `protein_fasta`, and `cds_fasta`.

Current functional manifest fields required by `FUNCTIONAL_MANIFEST_AUDIT`:

```text
species
assembly_name
genome_fasta
gff3
gtf
protein_fasta
cds_fasta
functional_annotation_tsv
dsxA
dsxB
dsx_genomic_region
dsx_protein_fasta
dsx_cds_fasta
manuscript_doi
source_url
resource_role
notes
```

Current EggNOG process: `FUNCTIONAL_EGGNOG_ANNOTATE` consumes `tuple val(meta), path(protein_fasta)` and emits `*.emapper.annotations`, `*.emapper.no_annotations`, and `*.eggnog_status.tsv`.

No separately implemented Pfam process was found in `main.nf` at this baseline. Pfam appears in functional table fields and documentation, but not as an independent workflow process.

Current phase 3 reporting has dsx-specific assumptions: selected rows must provide `dsx_genomic_region`, `dsx_protein_fasta`, and `dsx_cds_fasta`, and dsx propagation audit outputs are part of the phase 3 required inputs. Patch 1 makes no change to generic versus Zerene-specific reporting.

## 10. MultiQC And Reporting Contract

`MULTIQC_REPORT` discovers and builds custom content around these hardcoded names and path cues:

```text
assembly_basic_stats.tsv
read_length_summary.tsv
*_mqc.tsv
06_assembly_qc
01_read_qc
```

Existing MultiQC custom-content filenames must be preserved until regression tests prove an intentional migration. Important current filenames include:

```text
assembly_basic_stats_mqc.tsv
ont_read_length_summary_mqc.tsv
multiqc_custom_sources.tsv
```

## 11. Runtime And Host-Environment Contract

Current runtime assumptions include:

- direct `module load` inside process scripts;
- direct virtual-environment activation with `source "$EGGNOG_ENV/bin/activate"`;
- Singularity execution for Medaka, EDTA, and BRAKER3 container paths;
- `/home` visibility and bind mounts;
- `/scratch` visibility and bind mounts;
- `/mmfs1` visibility and bind mounts;
- `/tools` visibility for the EDTA Singularity binary;
- `/cm/shared/apps` visibility for EDTA container binds;
- wrapper login-shell initialization through `source ~/.bash_profile >/dev/null 2>&1 || true`.

Patch 1 does not normalize these paths or runtime assumptions.

## 12. Protected Public Interface

| interface | current value or behavior | protected through | allowed future extension | prohibited silent change |
| --- | --- | --- | --- | --- |
| workflow entry names | `FULL`, `READ_QC`, `ASSEMBLY`, `ASSEMBLY_QC`, `REPEAT_ANNOTATION`, `STRUCTURAL_ANNOTATION`, `FUNCTIONAL_ANNOTATION` | all modernization patches | add new entries | rename or remove existing entries |
| no-`-entry` behavior | unnamed workflow calls `FULL()` | all modernization patches | none without migration | changing default workflow target |
| wrapper variables | `ENTRY`, `RUN_TAG`, `RESUME`, `RESUME_SESSION_ID`, `CONCURRENT_RUN`, `ENTRY_*`, `POLISH_STRATEGY`, `RACON_ROUNDS`, `MEDAKA_MODEL`, `MEDAKA_IMG`, `RUN_HIFIASM_ONT`, `RUN_BRAKER3` | wrapper compatibility | add backend variables | removing or changing old env mappings |
| old polishing values | `racon_medaka`, `medaka_only`, `racon_only`, `none` remain protected; `medaka` and `racon` are aliases; `dorado` is reserved but non-runnable in Patch 2 | assembly modernization | implemented Dorado backend in a later patch | replacing old values or silently changing alias outputs |
| process names | current `main.nf` process names | active resume-sensitive runs | add new processes | renaming existing processes without migration |
| run scoping | `results/<run_tag>`, `runs/<run_tag>`, `manifests/runs/<run_tag>` | all patches | add run-scoped subdirectories | writing concurrent jobs to shared root manifests |
| output stage directories | `assembly_stages/01_flye` through `06_mapping_qc`, plus `01b_hifiasm_ont` | assembly modernization | add optional stage dirs | renumbering old dirs because defaults change |
| output filenames | `assembly.fasta`, `purged.fa`, `racon.fasta`, `consensus.fasta`, hifiasm primary FASTA, QC TSV names | assembly modernization | add backend-specific filenames | reusing old names for different semantics |
| assembly manifest schema | 11 columns listed in section 6 | handoff resolution | versioned sidecar/new manifest | reorder, rename, remove, or silently append strict-reader columns |
| repeat manifest schema | 9 columns listed in section 7 | handoff resolution | versioned sidecar/new manifest | changing `repeatmasker_softmasked` semantics silently |
| structural manifest schema | 10 columns listed in section 8 | functional handoff | backend-neutral manifest | changing legacy BRAKER3 manifest first |
| BRAKER3 stage name | `braker3` | structural compatibility | add peer backend stages elsewhere | repurposing `braker3` for another backend |
| explicit functional entry paths | all four GFF/GTF/protein/CDS paths plus genome id required | functional entry compatibility | add backend manifest selectors | allowing partial explicit sets silently |
| MultiQC filenames | `assembly_basic_stats.tsv`, `read_length_summary.tsv`, `*_mqc.tsv` | reporting compatibility | add new custom tables | removing old custom-content names |

## 13. Intentional Future Extension Points

These are future patches, not current behavior:

- polishing aliases for canonical names while preserving current values;
- Medaka-only default path;
- experimental Dorado polish backend;
- backend-neutral annotation manifest;
- Liftoff annotation projection backend;
- EGAPx external handoff/import;
- BRAKER4 external handoff/import;
- backend-aware functional annotation;
- reconciliation or canonical annotation selection.

EGAPx and BRAKER4 should be integrated first through external handoff/import boundaries, not through nested scheduler launches inside ordinary worker processes.

## 14. Compatibility-Change Procedure

Later patches that intentionally change a contract must:

1. identify the affected contract;
2. preserve the old interface through an alias or compatibility layer where feasible;
3. document the migration;
4. add regression validation;
5. avoid changing current process names during active resume-sensitive runs;
6. update `docs/OUTPUT_CONTRACTS.md` only in the patch that changes the behavior.

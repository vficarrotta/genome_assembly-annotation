# Current Architecture

Audit date: 2026-08-04

Scope: audit-only inspection of `main.nf`, `nextflow.config`, `Run_nf_gen-annot.sh`, manifests, helper scripts, README, and entrypoint docs. No production files were modified.

## Repository Shape

The production workflow is concentrated in one large DSL2 file, `main.nf`. I found no `include` statements and no imported `.nf` modules. `nextflow.config` provides parameters, SLURM/local profiles, process resources, and timeline/report/trace/DAG paths. `Run_nf_gen-annot.sh` is the main launcher and maps uppercase environment variables to Nextflow parameters.

Tracked or inspected support files include:

- `manifests/genomesheet.tsv`
- `manifests/annotationsheet.tsv`
- `docs/ENTRYPOINTS.md`
- `README.md`
- `scripts/parallel_assembly_testing.sh`
- `scripts/fetch_orthodb_lepidoptera_proteins.py`
- `scripts/dsx_hunter.sh`
- `scripts/dsx_sleuthing/sq3` through `sq8` shell scripts

The genomesheet schema is:

```text
genome_id, species, ont_pass_glob, genome_size, sex, ref_fasta, notes
```

The annotationsheet schema currently present is:

```text
genome_id, species, evidence_type, sample_id, transcripts_fasta, flnc_bam, proteins_faa, rnaseq_r1, rnaseq_r2, run_annotation
```

`main.nf` also expects additional annotation metadata fields for RNA-seq rows, such as `tissue`, `developmental_stage`, `sex`, `read_layout`, `strandedness`, and `platform`; missing values are supplied as empty/default fields when parsed.

## Run Scoping

Current run scoping is:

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
manifests/runs/<run_tag>/assembly_outputs.tsv
manifests/runs/<run_tag>/repeat_outputs.tsv
manifests/runs/<run_tag>/structural_annotation_outputs.tsv
```

The wrapper keeps `NXF_HOME` shared while setting run-specific `NXF_WORK` and `NXF_CACHE_DIR`. `nextflow.config` still hardcodes timeline/report/trace/DAG paths under `/scratch/vzf0010/gen_annot/runs/${params.run_tag}`.

## Entrypoints

Named workflows are defined in `main.nf`:

- `FULL`
- `READ_QC`
- `ASSEMBLY`
- `ASSEMBLY_QC`
- `REPEAT_ANNOTATION`
- `STRUCTURAL_ANNOTATION`
- `FUNCTIONAL_ANNOTATION`

The default unnamed workflow calls `FULL()`, preserving no-`-entry` behavior.

## Current Graph

Current full graph, with parameter-controlled branches:

```text
genomesheet
  -> GENOME_READS
  -> READ_QC_RUN
  -> ASSEMBLE_FLYE
  -> PURGE_DUPS_SELF
  -> POLISH_RACON when polish_strategy in racon_medaka,racon_only
  -> POLISH_MEDAKA when polish_strategy in racon_medaka,medaka_only
  -> ASSEMBLY_QC_RUN
  -> ASSEMBLY_STAGE_QC
  -> FINAL_READ_MAPPING_QC
  -> ASSEMBLY_EVIDENCE_MANIFEST
  -> ASSEMBLY_OUTPUT_FRAGMENT
  -> MERGE_ASSEMBLY_OUTPUTS

GENOME_READS
  -> HIFIASM_ONT_ASSEMBLE when run_hifiasm_ont=true
  -> ASSEMBLY_STAGE_QC_HIFIASM
  -> FINAL_READ_MAPPING_QC_HIFIASM
  -> ASSEMBLY_CANDIDATE_COMPARISON
  -> ASSEMBLY_OUTPUT_FRAGMENT

final Flye-derived genome
  -> EDTA_REPEAT
  -> REPEATMASKER_CUSTOM
  -> REPEAT_OUTPUT_FRAGMENT
  -> MERGE_REPEAT_OUTPUTS

masked genome plus annotationsheet
  -> ISOSEQ_MAP_TRANSCRIPTS
  -> ISOSEQ_STRINGTIE_SAMPLE
  -> ISOSEQ_MERGE_STRINGTIE
  -> RNASEQ_QC
  -> STAR_INDEX
  -> STAR_ALIGN_RNASEQ
  -> RNASEQ_STRINGTIE_SAMPLE
  -> RNASEQ_MERGE_STRINGTIE
  -> MINIPROT_ALIGN_PROTEINS
  -> BRAKER3_RUN
  -> STRUCTURAL_OUTPUT_FRAGMENT
  -> MERGE_STRUCTURAL_OUTPUTS
  -> ANNOTATION_BUNDLE

functional_annotationsheet or structural handoff
  -> FUNCTIONAL_MANIFEST_AUDIT
  -> FUNCTIONAL_FASTA_STATS
  -> FUNCTIONAL_PHASE1_SUMMARY
  -> FUNCTIONAL_EGGNOG_ANNOTATE
  -> FUNCTIONAL_EGGNOG_SUMMARY
  -> FUNCTIONAL_DSX_PROPAGATION_AUDIT
  -> FUNCTIONAL_PHASE2_SUMMARY
  -> FUNCTIONAL_PHASE3_REPORT

selected report inputs
  -> MULTIQC_REPORT
```

## Assembly

Flye is the primary assembler. `ASSEMBLE_FLYE` consumes `tuple val(meta), path(ont_reads)` and emits `tuple val(meta), path("flye/assembly.fasta")`. The command uses `${params.flye_bin}`, `--nano-hq`, optional genome size, `--threads`, and `--out-dir flye`.

hifiasm-ONT is an experimental parallel branch. `HIFIASM_ONT_ASSEMBLE` consumes the same ONT reads and emits `${meta.id}.hifiasm_ont.primary.fa`, the raw `hifiasm_out` directory, and assembly evidence. It extracts FASTA from `${meta.id}.hifiasm_ont.bp.p_ctg.gfa`. It is not sent through purge_dups, Racon, or Medaka, and its manifest row is `is_final=false`.

The primary Flye path is currently:

```text
Flye -> purge_dups -> optional Racon -> optional Medaka -> assembly QC -> mapping QC
```

The branch default currently remains `polish_strategy=racon_medaka` and `racon_rounds=1`, although the planned target architecture wants Medaka-only as the future default.

## Repeat Annotation

`EDTA_REPEAT` runs EDTA in a Singularity container with `/home`, `/scratch`, `/mmfs1`, `/tools`, and `/cm/shared/apps` bind mounts. It writes `edta_out` and `edta_manifest.tsv`.

`REPEATMASKER_CUSTOM` uses the EDTA TE library selected by filename patterns and runs RepeatMasker with `-xsmall -gff`. It emits a `repeatmasker` directory and copies the selected masked FASTA to `${meta.id}.softmasked.fa`.

`REPEAT_OUTPUT_FRAGMENT` scans only top-level `*.fa*` files in the repeatmasker directory and marks `*.softmasked.fa` as final.

## Structural Annotation

Current structural annotation is evidence preparation plus optional BRAKER3:

- Iso-Seq transcripts are mapped with minimap2 splice mode and summarized with StringTie.
- RNA-seq reads are optionally QCed, indexed/aligned with STAR, and summarized with StringTie.
- Protein evidence is optionally aligned with miniprot.
- BRAKER3 consumes RNA BAMs and the masked genome, plus optional global `protein_db_faa`.
- `ANNOTATION_BUNDLE` packages genome and evidence files.

`BRAKER3_RUN` is the only structural backend that creates `structural_annotation_outputs.tsv`. The structural manifest stage is fixed to `braker3`; artifacts are selected by patterns such as `braker.gff3`, `braker.gtf`, `augustus.hints.aa`, and `augustus.hints.codingseq`.

## Functional Annotation

Functional annotation consumes either `params.functional_annotationsheet` or entry-specific explicit/manifest-resolved structural products. It assumes a complete set of:

```text
gff3, gtf, protein_fasta, cds_fasta
```

EggNOG annotation runs as `FUNCTIONAL_EGGNOG_ANNOTATE`; Pfam is mentioned in repository docs and final table fields but no separate Pfam process was found in `main.nf`. The phase 3 report is designed around one structural annotation set per selected species/assembly and has special `dsx` columns.

## Reporting

`MULTIQC_REPORT` receives collected report inputs and searches both the staged workdir and `params.outdir` for known filenames. It has hardcoded logic for:

- `assembly_basic_stats.tsv`
- `read_length_summary.tsv`
- `*_mqc.tsv`
- published paths containing `06_assembly_qc`
- published paths containing `01_read_qc`

It publishes to `results/<run_tag>/90_reports`.

# Phase A Provenance Audit README

## Scope

Audit-only provenance reconstruction for the candidate *Zerene cesonia* 2.0 assembly in `C:\dev\gen_annot`.

Output directory:

```text
planning/zces_2_0_release_audit/01_phaseA_provenance/
```

## Files Inspected

Repository files:

```text
README.md
Run_nf_gen-annot.sh
main.nf
nextflow.config
manifests/genomesheet.tsv
manifests/annotationsheet.tsv
manifests/functional_annotation.xlsx
scripts/dsx_sleuthing/sq1_sq8_dsx_sleuthing_summary.txt
scripts/dsx_sleuthing/Dsx Tandem Duplicate Sleuthing Summary.docx
scripts/dsx_sleuthing/sq3/01_map_sanger_dsx_to_genome.sh
scripts/dsx_sleuthing/sq3/02_map_reference_dsx_proteins_to_zces.sh
scripts/dsx_sleuthing/sq3/03_summarize_dsx_mapping_evidence.sh
scripts/dsx_sleuthing/sq4/04_extract_dsx_locus_rna_evidence.sh
scripts/dsx_sleuthing/sq5/05_reconstruct_dsxA_model.sh
scripts/dsx_sleuthing/sq6/06_reconstruct_dsxB_model.sh
scripts/dsx_sleuthing/sq7/07_validate_curated_dsx_models.sh
scripts/dsx_sleuthing/sq8/08_merge_curated_dsx_patch.sh
```

External evidence inputs, read unchanged:

```text
C:/dev/multiome_pipeline_refactor/Zces/assembly/assembly_basic_stats.tsv
C:/dev/multiome_pipeline_refactor/Zces/assembly/zc_ont_v1_assembly_basic_stats_mqc.tsv
C:/dev/multiome_pipeline_refactor/Zces/assembly/zc_ont_v1_final_read_mapping_stats_mqc.tsv
C:/dev/multiome_pipeline_refactor/Zces/assembly/zc_ont_v1_final_read_mapping_stats_raw.tsv
```

Repository file inventory also noted the present downstream curated dsx FASTAs under:

```text
scripts/dsx_sleuthing/final_dsx/
```

## Commands Used

Read/inventory commands:

```powershell
Get-Location
rg --files
Get-ChildItem -Force -Recurse -File
Get-ChildItem C:\dev\multiome_pipeline_refactor\Zces\assembly -File
Get-Content <text files>
Select-String -Path <files> -Pattern <assembly/provenance terms>
git status --short
git log --oneline --decorate --all --stat -n 20
```

Targeted searches included terms such as:

```text
zces-2.0
zc_ont_v1
Zerene
cesonia
assembly
Flye
hifiasm
purge_dups
Racon
Medaka
consensus
FASTQ
ONT
minimap2
BUSCO
contam
organelle
sha256
checksum
SouthernDog
AUJRC018
FBF75076
20260206
```

Spreadsheet/document extraction commands used Python read-only ZIP/XML parsing for:

```text
manifests/functional_annotation.xlsx
scripts/dsx_sleuthing/Dsx Tandem Duplicate Sleuthing Summary.docx
```

`openpyxl` was checked but was not installed; no package installation was attempted.

## Exclusions

No assemblers, mappers, polishing tools, purging tools, BUSCO, Merqury, QUAST, contamination screens, or repeat tools were run. No reference FASTAs, annotation files, logs, production scripts, pipeline configuration, or external evidence TSVs were modified.

Large biological data were not inspected. FASTA-like files present in `scripts/dsx_sleuthing/final_dsx/` were inventoried by filename only because they are downstream annotation artifacts, not assembly-generation evidence.

## Audit Limitations

The checkout does not contain raw sequencing reads, Nextflow work directories, `.command.sh` files, `.command.out`/`.command.err`, Flye logs, purge_dups logs, Racon logs, Medaka logs, final release FASTA, release packaging commands, or generated checksum manifests.

As a result, the audit confirms the configured workflow and supplied QC summaries, but cannot prove execution-time tool versions, exact expanded FASTQ list, runtime overrides, or the exact copy/rename operation that produced `/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta`.

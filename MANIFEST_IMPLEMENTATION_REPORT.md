# MANIFEST_IMPLEMENTATION_REPORT.md

## Summary

Implemented the approved four-species manifest normalization from `DATA_IMPLEMENTATION_PLAN.md`.

Changed files:

- `manifests/annotationsheet.tsv`
- `scripts/validate_manifest_paths.sh`
- `MANIFEST_IMPLEMENTATION_REPORT.md`

Unchanged files:

- `manifests/genomesheet.tsv`
- `manifests/functional_annotation.tsv`
- `manifests/functional_annotation.xlsx`
- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`

No workflow parser, assembly logic, structural-annotation execution logic, functional-annotation algorithm, or chromosome-scaffolding code was changed.

## Manifest semantics implemented

### `genomesheet.tsv`

The existing four focal genome rows were preserved unchanged:

| genome_id | species |
|---|---|
| `zc_ont_v1` | `Zerene_cesonia` |
| `so_ont_v1` | `Eurema_nicippe` |
| `ps_ont_v1` | `Phoebis_sennae` |
| `ed_ont_v1` | `Eurema_daira` |

No Hi-C, chromosome-scaffolding, YaHS, HapHiC, or RagTag fields were added.

### `annotationsheet.tsv`

`annotationsheet.tsv` is now the unified raw structural-annotation evidence manifest for:

- Iso-Seq evidence.
- short-read RNA-seq evidence.
- protein evidence, if later added.

The normalized header is:

```text
genome_id	species	evidence_type	sample_id	tissue	developmental_stage	sex	read_layout	strandedness	platform	transcripts_fasta	flnc_bam	proteins_faa	rnaseq_r1	rnaseq_r2	run_annotation	notes
```

`developmental_stage` is used instead of `dev_stage`.

### `functional_annotation.tsv`

`functional_annotation.tsv` was not modified. It remains the machine-readable comparative/reference/current-annotation resource manifest consumed by the existing workflow.

### `functional_annotation.xlsx`

The XLSX file was not modified and no XLSX parser was added. It remains a human/reference spreadsheet.

## Rows before and after

### Before

| genome_id | evidence_type | rows |
|---|---:|---:|
| `zc_ont_v1` | `isoseq` | 4 |

Total rows before: 4

### After

| genome_id | evidence_type | rows |
|---|---:|---:|
| `zc_ont_v1` | `isoseq` | 4 |
| `zc_ont_v1` | `rnaseq_short` | 136 |
| `ps_ont_v1` | `rnaseq_short` | 3 |
| `ed_ont_v1` | `rnaseq_short` | 2 |
| `so_ont_v1` | `rnaseq_short` | 3 |

Total rows after: 148

No OrthoDB protein rows were added, per the instruction not to add them unless already present and required for existing Zerene functionality.

## RNA datasets represented

### `Zerene_cesonia` / `zc_ont_v1`

Preserved Iso-Seq samples:

- `1_MFW`
- `2_MHW`
- `5_FFW`
- `6_FHW`

Added short-read RNA-seq evidence from:

- `RNAseq_wings_head_thorax_2016`
- `RNAseq_wing_disc_2018`

The 2016 evidence is represented by 8 rows using lane globs already supported by the current parser:

- `zc_2016_11`
- `zc_2016_38`
- `zc_2016_48`
- `zc_2016_57`
- `zc_2016_63`
- `zc_2016_85`
- `zc_2016_head`
- `zc_2016_thorax`

The 2018 wing-disc evidence is represented by 128 technical FASTQ-pair rows normalized from 48 biological sample rows in the inventory manifest snapshot.

### `Phoebis_sennae` / `ps_ont_v1`

Added short-read RNA-seq evidence from `Psennae`:

- `psennae_head`
- `psennae_legs`
- `psennae_thorax`

### `Eurema_daira` / `ed_ont_v1`

Added short-read RNA-seq evidence from `Edaira`:

- `edaira_head`
- `edaira_thorax`

### `Eurema_nicippe` / `so_ont_v1`

Added short-read RNA-seq evidence from `Anicippe`:

- `anicippe_head`
- `anicippe_legs`
- `anicippe_thorax`

## Technical-replicate normalization performed

No comma-separated FASTQ list parser support was added.

For `RNAseq_wing_disc_2018`, the inventory manifest snapshot grouped multiple technical FASTQ pairs in comma-separated `rnaseq_r1` and `rnaseq_r2` fields. These were normalized into one row per exact R1/R2 technical pair.

Deterministic sample-id suffixes were added from the inventory batch directory:

- `_batch1`
- `_batch2`
- `_batch3_a`
- `_batch3_b`

Examples:

- `zc_2018_ZWD101` became `zc_2018_ZWD101_batch1` and `zc_2018_ZWD101_batch2`.
- `zc_2018_ZWD111` became `zc_2018_ZWD111_batch1`, `zc_2018_ZWD111_batch2`, and `zc_2018_ZWD111_batch3_a`.
- `zc_2018_ZWD207` became `zc_2018_ZWD207_batch1`, `zc_2018_ZWD207_batch2`, and `zc_2018_ZWD207_batch3_b`.

Each normalized row preserves the original biological sample identity in `notes`, for example:

```text
biological_sample=zc_2018_ZWD249; technical_pair=3; normalized from inventory grouped row
```

The inventory spelling in exact FASTQ paths was preserved, including `ZDW217` and `ZDW233` filenames in Batch3-A paths.

No FASTQ files were merged physically.

## Unresolved metadata fields

The following fields remain `unknown`, `NA`, or inventory-derived where no stronger metadata were available:

- Developmental stage for the 2018 Zerene wing-disc samples.
- Sex for the 2018 Zerene wing-disc samples.
- Strandedness for all short-read RNA-seq rows.
- Developmental stage and sex for `Psennae`, `Edaira`, and `Anicippe` RNA rows.

These were intentionally not inferred beyond the inventory/manifests.

## Paths requiring HPC confirmation

Raw data are not available locally. All `/scratch` and `/home` paths remain to be confirmed on Easley/HPC.

Path classes requiring HPC validation:

- Four `ont_pass_glob` values in `genomesheet.tsv`.
- Four Zerene Iso-Seq `transcripts_fasta` paths.
- Four Zerene Iso-Seq `flnc_bam` paths.
- Eight Zerene 2016 RNA-seq lane-glob R1/R2 pairs.
- 128 Zerene 2018 exact technical R1/R2 pairs.
- Eight non-Zerene RNA_annot exact R1/R2 pairs.
- Existing comparative/reference/current annotation paths in `functional_annotation.tsv`.

Use:

```bash
bash scripts/validate_manifest_paths.sh
```

on Easley/HPC from the project root to validate schemas and path/glob resolution.

For local schema-only validation when `/scratch` is unavailable:

```bash
bash scripts/validate_manifest_paths.sh --schema-only
```

## Validation mechanism added

Added:

`scripts/validate_manifest_paths.sh`

The script validates:

- Required columns in `genomesheet.tsv`, `annotationsheet.tsv`, and `functional_annotation.tsv`.
- Empty or duplicate `genome_id` values in `genomesheet.tsv`.
- Annotation `genome_id` values all exist in `genomesheet.tsv`.
- Supported annotation `evidence_type` values.
- Required fields by evidence type.
- Paired RNA rows contain both R1 and R2.
- No `rnaseq_r1` or `rnaseq_r2` field contains a comma.
- Unique sample identifiers within each genome/evidence context.
- Path-like manifest fields are absolute paths.
- File/glob path resolution when run without `--schema-only`.

## Validation performed locally

Performed local static/content checks:

- `bash -n scripts/validate_manifest_paths.sh`: passed.
- PowerShell manifest validation of headers, genome-id joins, evidence types, required evidence fields, RNA comma absence, and unique sample keys: passed.
- Counted annotation rows by `genome_id` and `evidence_type`: passed.
- Confirmed no comma remains in `manifests/annotationsheet.tsv`: passed.

Attempted local execution of:

```bash
bash scripts/validate_manifest_paths.sh --schema-only
```

The command could not be executed in this local Windows session because `bash.exe` failed to start with a logon-session error. This was an environment execution failure, not a script syntax failure. The script should be run on Easley/HPC for full validation.

## Parser/code changes

No parser changes were necessary.

No Nextflow code was changed.

No shell runner behavior was changed.

The manifest was normalized to the current parser contract: every `rnaseq_r1` and `rnaseq_r2` value contains either one exact absolute path or one supported glob, and no field contains comma-separated FASTQ lists.

## Guardrail confirmations

- No assembly logic was modified.
- No structural-annotation execution logic was modified.
- No functional-annotation algorithms were modified.
- No chromosome scaffolding tooling was added.
- The Chicago BAM was not classified or added to any manifest.
- No OrthoDB rows were added.
- Existing Zerene Iso-Seq evidence was preserved.
- `functional_annotation.tsv` retained its comparative/resource semantics.

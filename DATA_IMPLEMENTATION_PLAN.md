# DATA_IMPLEMENTATION_PLAN.md

## 1. Executive summary

This is a read-only data and manifest implementation plan for `gen_annot` using the local repository and the Codex inventory files as authoritative representations of the HPC project root `/scratch/vzf0010/gen_annot`.

The current local `manifests/genomesheet.tsv` already contains the four target ONT genome rows:

| genome_id | species | WGS dataset represented |
|---|---|---|
| zc_ont_v1 | Zerene_cesonia | SouthernDog_ZeCe_246ngInput_WGS_02062026 |
| so_ont_v1 | Eurema_nicippe | SleepyOrange_EuNi_210ngInput_WGS_121725 |
| ps_ont_v1 | Phoebis_sennae | 04052026_CloudlessSulp_PhSe_247ngInp_WGS |
| ed_ont_v1 | Eurema_daira | BarredYellow_EuDa_master combined ONT FASTQ |

The main gap is annotation evidence representation. The local `manifests/annotationsheet.tsv` contains only four Zerene cesonia Iso-Seq rows. The inventories show substantially more evidence that is not yet represented in the local annotation manifest:

- Zerene short-read RNA-seq evidence from `RNAseq_wing_disc_2018`.
- Zerene short-read RNA-seq evidence from `RNAseq_wings_head_thorax_2016`.
- Short-read RNA-seq evidence for `Phoebis_sennae`, `Eurema_daira`, and `Eurema_nicippe` under `Psennae`, `Edaira`, and `Anicippe`.
- A Lepidoptera OrthoDB protein resource proposed in the inventory manifest snapshot.

The existing `annotationsheet.tsv` schema and parser already support Iso-Seq rows, paired short-read RNA rows, and protein rows. Minimal schema changes do not appear necessary for the four-species annotation evidence itself. One implementation issue remains: the inventory-proposed Zerene 2018 RNA-seq rows use comma-separated FASTQ path lists for some samples, while the current Nextflow parser appears to pass each `rnaseq_r1` and `rnaseq_r2` field to a glob reader as a single pattern. Either those rows must be normalized to one glob/row or one file pair/row, or the parser must be extended to split comma-delimited path lists.

The local `manifests/functional_annotation.tsv` and `manifests/functional_annotation.xlsx` require careful semantic handling. The pipeline currently consumes `functional_annotation.tsv` as a comparative/reference/current annotation resource manifest, not as raw Zerene Iso-Seq evidence. The XLSX file appears to be a spreadsheet version/source for comparative/reference annotation resources and is not parsed by the workflow. This differs from the stated semantic expectation that `functional_annotation.tsv` documents Zerene Iso-Seq evidence. That conflict should be resolved before renaming or repurposing manifests.

The file `chicagoLibrary1.final.scaffolds.single-haplotype.snap.md.sorted.bam` is present in the Zerene RNA inventory, but no usage was found in `main.nf`, `nextflow.config`, `Run_nf_gen-annot.sh`, or `scripts/`. It should not be assigned a transcript-evidence role without human confirmation.

## 2. Current manifest architecture

### 2.1 `genomesheet.tsv`

Local file inspected:

`manifests/genomesheet.tsv`

Current columns:

| column | observed use |
|---|---|
| `genome_id` | Required. Used as the stable key for genome metadata, assembly channels, and annotation joins. |
| `species` | Optional metadata with default `unknown_species`; used in metadata and reporting. |
| `ont_pass_glob` | Required. Expanded to ONT genomic read files by the workflow. |
| `genome_size` | Optional metadata with default `350m`; passed to assembly steps such as Flye. |
| `sex` | Optional metadata with default `unknown`. |
| `ref_fasta` | Optional metadata. Not the ONT assembly input. |
| `notes` | Optional metadata. |

Implementation notes from `main.nf`:

- The workflow requires `params.genomesheet`.
- Each row must contain `genome_id` and `ont_pass_glob`.
- `ont_pass_glob` is expanded with `readListFromGlob(passGlob, true)`.
- The manifest is already structured for multiple genomes.
- The local file already contains all four target genome rows.

No schema change is required for the four ONT genome assemblies.

### 2.2 `annotationsheet.tsv`

Local file inspected:

`manifests/annotationsheet.tsv`

Current local columns:

| column | observed use |
|---|---|
| `genome_id` | Required. Joined against assembled/masked genome records. |
| `species` | Optional metadata. |
| `evidence_type` | Required. Determines evidence branch. |
| `sample_id` | Optional metadata; defaults to `sample`. |
| `transcripts_fasta` | Used for Iso-Seq transcript evidence. |
| `flnc_bam` | Preserved metadata for Iso-Seq evidence. |
| `proteins_faa` | Used by protein/miniprot evidence branch. |
| `rnaseq_r1` | Used by short-read RNA branch. |
| `rnaseq_r2` | Used by short-read RNA branch when paired. |
| `run_annotation` | Optional boolean; defaults to true if missing. |

Additional columns supported by `main.nf` even though absent from the local file:

| supported column | behavior |
|---|---|
| `tissue` | Optional metadata; defaults to `NA`. |
| `developmental_stage` | Optional metadata. |
| `dev_stage` | Accepted alternate name for `developmental_stage`. |
| `sex` | Optional metadata; defaults to `mixed`. |
| `read_layout` | Optional; defaults to `paired`. |
| `strandedness` | Optional metadata; defaults to `unstranded`. |
| `platform` | Optional metadata; defaults to `NA`. |
| `notes` | Optional metadata. |

Recognized evidence types in the workflow:

| evidence type | branch |
|---|---|
| `isoseq` | Iso-Seq transcript mapping and StringTie integration. |
| `rnaseq_short` | Short-read RNA-seq QC, STAR alignment, StringTie integration. |
| `rnaseq` | Alias accepted for short-read RNA. |
| `short_rna` | Alias accepted for short-read RNA. |
| `short-read-rna` | Alias accepted for short-read RNA. |
| `protein` | Protein evidence via miniprot. |

Current local data coverage:

- 4 rows, all `zc_ont_v1`, all `evidence_type=isoseq`.
- No local rows for Zerene short-read RNA.
- No local rows for `so_ont_v1`, `ps_ont_v1`, or `ed_ont_v1`.
- No local protein evidence rows.

Inventory data coverage:

- `codex_manifest_inventory.txt` and `codex_data_inventory.txt` include a richer proposed `annotationsheet.tsv` snapshot with Zerene Iso-Seq, Zerene short-read RNA, and a Lepidoptera OrthoDB protein row.
- `codex_fastq_inventory.txt` includes RNA FASTQ paths for `Anicippe`, `Edaira`, and `Psennae`.

### 2.3 `functional_annotation.tsv`

Local file inspected:

`manifests/functional_annotation.tsv`

Current columns:

| column |
|---|
| `species` |
| `assembly_name` |
| `genome_fasta` |
| `gff3` |
| `gtf` |
| `protein_fasta` |
| `cds_fasta` |
| `functional_annotation_tsv` |
| `dsxA` |
| `dsxB` |
| `dsx_genomic_region` |
| `dsx_protein_fasta` |
| `dsx_cds_fasta` |
| `manuscript_doi` |
| `source_url` |
| `resource_role` |
| `notes` |

Observed local rows:

- `bombyx_mori`
- `colias_eurytheme`
- `colias_croceus`
- `heliconius_melpomene_1`
- `heliconius_melpomene_2`
- `zerene_cesonia`

Implementation notes from `main.nf`:

- The workflow parameter is `params.functional_annotationsheet`.
- The file is required only when `params.run_functional_annotation` is true.
- At minimum, `species` is required. `assembly_name` defaults to species if blank.
- Functional manifest audit and downstream functional stages use this file for comparative/reference/current annotation resources.
- The workflow does not parse XLSX files directly.

Important semantic conflict:

- The user context states that `functional_annotation.tsv` documents Zerene cesonia Iso-Seq evidence and `functional_annotation.xlsx` documents comparative/reference species resources.
- The local repository currently implements `functional_annotation.tsv` as the comparative/reference/current annotation resource manifest, while raw Zerene Iso-Seq evidence is represented in `annotationsheet.tsv`.
- This discrepancy should be resolved as a documentation/naming decision before changing parser behavior.

Minimal recommendation:

- Keep raw transcript/protein evidence in `annotationsheet.tsv`, because that matches current workflow code.
- Keep comparative/reference/current annotation resources in `functional_annotation.tsv`, because that matches current workflow code.
- Treat `functional_annotation.xlsx` as a human-maintained or historical spreadsheet source unless the team decides to build an explicit conversion step.

### 2.4 `functional_annotation.xlsx`

Located file:

`manifests/functional_annotation.xlsx`

Observed facts:

- The file exists locally.
- It is not parsed by `main.nf`, `nextflow.config`, `Run_nf_gen-annot.sh`, or scripts found in this audit.
- Its sheet dimensions and strings indicate it contains the same class of comparative/reference/current annotation resources as `functional_annotation.tsv`.

Recommendation:

- Do not make the workflow depend on XLSX.
- If the spreadsheet remains the human editing format, define an explicit manual/export or validation step that produces the TSV consumed by Nextflow.

## 3. Four-species evidence matrix

### 3.1 Genome assembly input

Facts from local `genomesheet.tsv`:

| genome_id | species | ONT WGS path/glob |
|---|---|---|
| zc_ont_v1 | Zerene_cesonia | `/scratch/vzf0010/gen_annot/SouthernDog_ZeCe_246ngInput_WGS_02062026/AUJRC018/20260206_0902_MN39112_FBF75076_2b34587c/fastq_pass/*.fastq.gz` |
| so_ont_v1 | Eurema_nicippe | `/scratch/vzf0010/gen_annot/SleepyOrange_EuNi_210ngInput_WGS_121725/no_sample_id/20251217_1204_MN39112_FBE88834_65d3aa0d/fastq_pass/*.fastq.gz` |
| ps_ont_v1 | Phoebis_sennae | `/scratch/vzf0010/gen_annot/04052026_CloudlessSulp_PhSe_247ngInp_WGS/no_sample_id/20260405_1231_MN39112_FBG04915_4c68feca/fastq_pass/*.fastq.gz` |
| ed_ont_v1 | Eurema_daira | `/scratch/vzf0010/gen_annot/BarredYellow_EuDa_master/fastq_combined/*.fastq.gz` |

The WGS paths are represented in the inventory files and the local genomesheet. No Hi-C or chromosome-scaffolding inputs are required for this task.

### 3.2 Short-read RNA-seq evidence

Facts from inventories:

| genome_id | species | RNA dataset | observed paired-end samples |
|---|---|---|---|
| zc_ont_v1 | Zerene_cesonia | `RNAseq_wing_disc_2018` | ZWD samples in `codex_zerene_rna_inventory.txt` and richer inventory manifest snapshot. |
| zc_ont_v1 | Zerene_cesonia | `RNAseq_wings_head_thorax_2016` | `11`, `38`, `48`, `57`, `63`, `85`, `Head`, `Thorax` in inventory manifest snapshot and RNA inventory. |
| ps_ont_v1 | Phoebis_sennae | `Psennae` | Head, Legs, Thorax. |
| ed_ont_v1 | Eurema_daira | `Edaira` | Head, Thorax. |
| so_ont_v1 | Eurema_nicippe | `Anicippe` | Head, Legs, Thorax. |

The three non-Zerene RNA datasets are present in `codex_fastq_inventory.txt` as exact paired FASTQ paths under `/scratch/vzf0010/RNA_annot`.

### 3.3 Iso-Seq evidence

Facts from local `annotationsheet.tsv`:

| genome_id | species | sample_id | evidence |
|---|---|---|---|
| zc_ont_v1 | Zerene_cesonia | `1_MFW` | Iso-Seq `transcripts.fasta` and `flnc.bam`. |
| zc_ont_v1 | Zerene_cesonia | `2_MHW` | Iso-Seq `transcripts.fasta` and `flnc.bam`. |
| zc_ont_v1 | Zerene_cesonia | `5_FFW` | Iso-Seq `transcripts.fasta` and `flnc.bam`. |
| zc_ont_v1 | Zerene_cesonia | `6_FHW` | Iso-Seq `transcripts.fasta` and `flnc.bam`. |

No Iso-Seq evidence was found in the inspected inventories for `ps_ont_v1`, `ed_ont_v1`, or `so_ont_v1`.

### 3.4 Comparative/reference annotation resources

Facts from local `functional_annotation.tsv` and XLSX:

| species/resource | role |
|---|---|
| `bombyx_mori` | matched reference |
| `colias_eurytheme` | matched reference-derived proteome |
| `colias_croceus` | matched reference-derived proteome |
| `heliconius_melpomene_1` | annotated proteome |
| `heliconius_melpomene_2` | chromosome genome only |
| `zerene_cesonia` | focal species curated dsx/current annotation resource |

These are not raw RNA transcript evidence. They should remain separate from `annotationsheet.tsv` rows.

### 3.5 Existing annotation inputs

Current local representation:

- Zerene Iso-Seq is represented in `annotationsheet.tsv`.
- Comparative/reference/current annotation resources are represented in `functional_annotation.tsv`.
- The local `annotationsheet.tsv` does not yet represent short-read RNA-seq for any species.
- The local `annotationsheet.tsv` does not yet represent the additional three target species.
- The local `annotationsheet.tsv` does not yet represent generic protein evidence rows.

## 4. Identified gaps and ambiguities

### 4.1 Local annotation manifest is incomplete relative to inventories

The local `annotationsheet.tsv` contains only Zerene Iso-Seq rows. It should be expanded or regenerated from an authoritative manifest source before four-species annotation development continues.

Required missing representation:

- Zerene 2016 and 2018 short-read RNA-seq rows.
- `Phoebis_sennae` short-read RNA-seq rows from `Psennae`.
- `Eurema_daira` short-read RNA-seq rows from `Edaira`.
- `Eurema_nicippe` short-read RNA-seq rows from `Anicippe`.

Optional but likely useful representation:

- Generic Lepidoptera protein evidence rows, if protein evidence should be used for all target species.

### 4.2 Comma-separated FASTQ lists are not currently safe

The richer inventory manifest snapshot uses comma-separated file lists for some Zerene RNA-seq rows. The current `main.nf` RNA branch appears to pass `rnaseq_r1` and `rnaseq_r2` directly to `readListFromGlob()` as single glob strings.

Risk:

- A comma-separated list such as `fileA.fastq.gz,fileB.fastq.gz` may be treated as one invalid glob instead of two paths.

Minimal options:

1. Normalize manifests so each `rnaseq_r1` and `rnaseq_r2` field is either one exact path or one glob pattern that expands correctly.
2. Add parser support for comma-separated file lists in `rnaseq_r1` and `rnaseq_r2`.

Because this task is planning-only, no code or manifest changes were made.

### 4.3 Functional annotation TSV semantics conflict with requested description

The requested context distinguishes:

- `functional_annotation.tsv` as Zerene Iso-Seq evidence.
- `functional_annotation.xlsx` as other-species comparative/reference resources.

The local repository currently implements:

- Raw Zerene Iso-Seq evidence in `annotationsheet.tsv`.
- Comparative/reference/current annotation resources in `functional_annotation.tsv`.
- XLSX as an unparsed spreadsheet artifact.

Changing that semantics would require workflow and documentation changes. The minimal compatible plan is to preserve current code semantics and clarify manifest naming/documentation.

### 4.4 `chicagoLibrary1...bam` has no confirmed pipeline role

The inventory file `codex_zerene_rna_inventory.txt` lists:

`chicagoLibrary1.final.scaffolds.single-haplotype.snap.md.sorted.bam`

No reference to this BAM was found in `main.nf`, `nextflow.config`, `Run_nf_gen-annot.sh`, or `scripts/` during this audit, aside from inventory/planning files. It must not be classified as RNA evidence merely from path or filename. Human confirmation is required before adding it to any manifest.

### 4.5 Species/sample metadata should be normalized

The pipeline supports useful optional metadata columns that are absent from the local `annotationsheet.tsv`:

- `tissue`
- `developmental_stage` or `dev_stage`
- `sex`
- `read_layout`
- `strandedness`
- `platform`
- `notes`

The inventories contain tissue/sample semantics for many RNA rows. Adding these columns would improve provenance without requiring schema changes.

## 5. Recommended manifest state

### 5.1 `genomesheet.tsv`

Recommendation:

- Keep the existing schema.
- Keep all four current rows.
- Validate all four `ont_pass_glob` values on the HPC before execution.
- Do not add Hi-C or chromosome scaffolding columns for this task.

No non-applied genome rows are needed because the local file already contains the required four rows.

### 5.2 `annotationsheet.tsv`

Recommendation:

- Use `annotationsheet.tsv` as the unified evidence manifest for raw annotation evidence:
  - Iso-Seq transcript evidence.
  - Short-read RNA-seq evidence.
  - Protein evidence for miniprot, if used.
- Expand the header to include optional metadata columns that the workflow already consumes.
- Add rows for the missing RNA evidence using exact inventory paths.
- Avoid comma-delimited FASTQ lists unless parser support is added first.

Recommended normalized header:

```text
genome_id	species	evidence_type	sample_id	tissue	developmental_stage	sex	read_layout	strandedness	platform	transcripts_fasta	flnc_bam	proteins_faa	rnaseq_r1	rnaseq_r2	run_annotation	notes
```

The current workflow accepts `dev_stage` as an alternate for `developmental_stage`, but `developmental_stage` is clearer and should be preferred.

#### Non-applied examples: three non-Zerene short-read RNA rows

These examples use exact paths found in `codex_fastq_inventory.txt`. They are examples only and have not been applied.

```text
ps_ont_v1	Phoebis_sennae	rnaseq_short	psennae_head	head	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Head_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Head_R2_001.fastq.gz	true	RNA_annot/Psennae inventory
ps_ont_v1	Phoebis_sennae	rnaseq_short	psennae_legs	legs	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Legs_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Legs_R2_001.fastq.gz	true	RNA_annot/Psennae inventory
ps_ont_v1	Phoebis_sennae	rnaseq_short	psennae_thorax	thorax	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Thorax_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Psennae/AUCE007-ClSu-Thorax_R2_001.fastq.gz	true	RNA_annot/Psennae inventory
ed_ont_v1	Eurema_daira	rnaseq_short	edaira_head	head	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Edaira/AUCE005-BaYe-Head_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Edaira/AUCE005-BaYe-Head_R2_001.fastq.gz	true	RNA_annot/Edaira inventory
ed_ont_v1	Eurema_daira	rnaseq_short	edaira_thorax	thorax	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Edaira/AUCE005-BaYe-Thorax_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Edaira/AUCE005-BaYe-Thorax_R2_001.fastq.gz	true	RNA_annot/Edaira inventory
so_ont_v1	Eurema_nicippe	rnaseq_short	anicippe_head	head	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Head_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Head_R2_001.fastq.gz	true	RNA_annot/Anicippe inventory
so_ont_v1	Eurema_nicippe	rnaseq_short	anicippe_legs	legs	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Legs_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Legs_R2_001.fastq.gz	true	RNA_annot/Anicippe inventory
so_ont_v1	Eurema_nicippe	rnaseq_short	anicippe_thorax	thorax	unknown	unknown	paired	unknown	Illumina				/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Thorax_R1_001.fastq.gz	/scratch/vzf0010/RNA_annot/Anicippe/AUHW058-SlOr-Thorax_R2_001.fastq.gz	true	RNA_annot/Anicippe inventory
```

#### Non-applied examples: existing Zerene Iso-Seq rows with normalized metadata

These examples preserve the current local paths but add metadata columns.

```text
zc_ont_v1	Zerene_cesonia	isoseq	1_MFW	wing	unknown	male	single	NA	PacBio_IsoSeq	/scratch/vzf0010/kinnex_dec2025/1_MFW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/transcripts.fasta	/scratch/vzf0010/kinnex_dec2025/1_MFW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/flnc.bam			true	Existing Zerene Iso-Seq evidence
zc_ont_v1	Zerene_cesonia	isoseq	2_MHW	wing	unknown	male	single	NA	PacBio_IsoSeq	/scratch/vzf0010/kinnex_dec2025/2_MHW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/transcripts.fasta	/scratch/vzf0010/kinnex_dec2025/2_MHW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/flnc.bam			true	Existing Zerene Iso-Seq evidence
zc_ont_v1	Zerene_cesonia	isoseq	5_FFW	wing	unknown	female	single	NA	PacBio_IsoSeq	/scratch/vzf0010/kinnex_dec2025/5_FFW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/transcripts.fasta	/scratch/vzf0010/kinnex_dec2025/5_FFW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/flnc.bam			true	Existing Zerene Iso-Seq evidence
zc_ont_v1	Zerene_cesonia	isoseq	6_FHW	wing	unknown	female	single	NA	PacBio_IsoSeq	/scratch/vzf0010/kinnex_dec2025/6_FHW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/transcripts.fasta	/scratch/vzf0010/kinnex_dec2025/6_FHW/ANALYSIS/SMRT13.1_Iso-seq_Dec042025/flnc.bam			true	Existing Zerene Iso-Seq evidence
```

Human review is needed for tissue and developmental-stage values in these examples; current sample IDs imply sex and possibly tissue, but the plan should not depend on inferred biology without confirmation.

#### Non-applied examples: protein evidence

The inventory manifest snapshot includes this protein resource path:

`/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa`

Current code joins protein rows to genomes by `genome_id`; therefore one protein row for `zc_ont_v1` would not automatically apply to the other three species. If the intent is to use the same Lepidoptera protein evidence for all target genomes, add one row per genome_id after human confirmation.

Example pattern only:

```text
zc_ont_v1	Zerene_cesonia	protein	orthodb_lepidoptera	NA	NA	mixed	NA	NA	OrthoDB			/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa			true	Lepidoptera OrthoDB protein evidence for miniprot
ps_ont_v1	Phoebis_sennae	protein	orthodb_lepidoptera	NA	NA	mixed	NA	NA	OrthoDB			/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa			true	Lepidoptera OrthoDB protein evidence for miniprot
ed_ont_v1	Eurema_daira	protein	orthodb_lepidoptera	NA	NA	mixed	NA	NA	OrthoDB			/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa			true	Lepidoptera OrthoDB protein evidence for miniprot
so_ont_v1	Eurema_nicippe	protein	orthodb_lepidoptera	NA	NA	mixed	NA	NA	OrthoDB			/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa			true	Lepidoptera OrthoDB protein evidence for miniprot
```

### 5.3 Zerene 2016 and 2018 short-read RNA rows

Recommendation:

- Use the richer inventory manifest snapshot as the source for the intended Zerene row set.
- Before applying it, normalize any comma-separated FASTQ fields.

Options for the 2018 wing-disc dataset:

1. Split comma-separated multi-file sample entries into multiple technical-replicate rows with unique `sample_id` values.
2. Replace comma-separated exact paths with a single validated glob when the file layout permits.
3. Add parser support for comma-separated path lists and keep one biological sample row.

The safest manifest-only approach is option 1. The cleanest provenance approach may be option 3, but that requires code changes.

### 5.4 `functional_annotation.tsv`

Recommendation:

- Keep as comparative/reference/current annotation resource manifest.
- Do not add raw RNA evidence here.
- Confirm whether the local TSV is intended to be the machine-readable export of the XLSX.
- If yes, document that XLSX is not consumed directly and require TSV validation before workflow execution.

No schema change is required unless the team wants to add explicit fields separating:

- reference genome resources,
- reference annotation resources,
- focal existing annotations,
- focal candidate annotations,
- functional TSVs.

Current `resource_role` and `notes` appear adequate for minimal continuation.

## 6. Required code changes, if any

No code change appears necessary to represent:

- the four ONT WGS inputs,
- Iso-Seq evidence rows,
- simple paired-end RNA-seq rows with one R1 and one R2 path/glob per row,
- protein evidence rows keyed by genome_id,
- comparative/reference resources in `functional_annotation.tsv`.

Potential code changes are required only if one of the following decisions is made:

1. Keep comma-separated FASTQ lists in `annotationsheet.tsv`.
   - Required change: update the manifest parser/read helper path expansion to split comma-delimited `rnaseq_r1` and `rnaseq_r2` values, trim whitespace, expand each exact path/glob independently, and preserve deterministic order.

2. Use `functional_annotation.xlsx` directly.
   - Required change: add an XLSX parsing dependency or a pre-run conversion step.
   - Recommendation: avoid this; keep TSV as the workflow input.

3. Reassign `functional_annotation.tsv` to Iso-Seq semantics.
   - Required change: substantial workflow and parameter renaming/refactoring, because current code already uses it for functional/comparative resources.
   - Recommendation: do not do this unless the team intentionally changes manifest architecture.

4. Treat `chicagoLibrary1.final.scaffolds.single-haplotype.snap.md.sorted.bam` as evidence.
   - Required change depends on confirmed role. No role should be added without human confirmation.

## 7. Ordered implementation sequence

### Phase 1: Freeze manifest semantics

1. Decide and document that `annotationsheet.tsv` is the raw evidence manifest for Iso-Seq, short-read RNA, and protein evidence.
2. Decide and document that `functional_annotation.tsv` is the comparative/reference/current functional resource manifest consumed by the functional annotation workflow.
3. Decide whether `functional_annotation.xlsx` is archival, human-editing source, or deprecated.
4. Do not assign a role to `chicagoLibrary1...bam` until a human confirms its origin and intended use.

### Phase 2: Normalize `annotationsheet.tsv`

1. Expand the header to include supported metadata columns:
   - `tissue`
   - `developmental_stage`
   - `sex`
   - `read_layout`
   - `strandedness`
   - `platform`
   - `notes`
2. Preserve the four existing Zerene Iso-Seq rows.
3. Add Zerene 2016 RNA rows from the richer inventory manifest snapshot.
4. Add Zerene 2018 RNA rows from the richer inventory manifest snapshot after resolving comma-separated path handling.
5. Add `Psennae`, `Edaira`, and `Anicippe` short-read RNA rows using exact inventory paths and the genome IDs/species names from `genomesheet.tsv`.
6. Add protein rows only after deciding whether OrthoDB protein evidence should apply to all four genomes or only Zerene.

### Phase 3: Resolve multi-file FASTQ representation

Choose one of:

- Manifest-only normalization: one row per technical replicate or one row per valid glob.
- Parser change: support comma-separated path/glob lists.

Recommended decision:

- For immediate compatibility, avoid comma-separated fields and normalize to rows/globs the current code can expand.
- If preserving biological sample grouping is more important, implement and test comma-separated list support before applying those rows.

### Phase 4: Validate manifests on HPC

1. Validate TSV headers.
2. Validate all `genome_id` values in `annotationsheet.tsv` exist in `genomesheet.tsv`.
3. Validate every required path/glob resolves to at least one file on the HPC.
4. Validate paired RNA rows have matching non-empty R1 and R2 expansions.
5. Validate no comma-separated FASTQ field remains unless parser support exists.
6. Validate `functional_annotation.tsv` path fields used by the selected workflow exist on HPC.

### Phase 5: Dry-run workflow channels

1. Run Nextflow config validation without launching jobs.
2. Run a dry-run or lightweight channel-inspection mode if available.
3. Confirm one `genome_id` can be selected without disturbing other species.
4. Confirm annotation evidence joins by `genome_id` produce expected counts:
   - `zc_ont_v1`: Iso-Seq + short-read RNA + optional protein.
   - `ps_ont_v1`: short-read RNA + optional protein.
   - `ed_ont_v1`: short-read RNA + optional protein.
   - `so_ont_v1`: short-read RNA + optional protein.

### Phase 6: Per-species testing

1. Test manifest parsing for `zc_ont_v1`.
2. Test manifest parsing for `ps_ont_v1`.
3. Test manifest parsing for `ed_ont_v1`.
4. Test manifest parsing for `so_ont_v1`.
5. For annotation development, first run only the lowest-cost validation/QC entrypoints available.
6. Proceed to full four-species execution only after manifest parsing and evidence joins are confirmed.

## 8. Validation/test plan

### 8.1 Static manifest validation

Recommended checks:

- Confirm TSVs use tabs and LF line endings.
- Confirm no duplicate `genome_id` rows in `genomesheet.tsv`.
- Confirm every annotation `genome_id` exists in `genomesheet.tsv`.
- Confirm `evidence_type` belongs to the set consumed by the workflow:
  - `isoseq`
  - `rnaseq_short`
  - `rnaseq`
  - `short_rna`
  - `short-read-rna`
  - `protein`
- Confirm required fields by evidence type:

| evidence_type | required fields |
|---|---|
| `isoseq` | `genome_id`, `evidence_type`, `transcripts_fasta` |
| `rnaseq_short` and aliases | `genome_id`, `evidence_type`, `rnaseq_r1`; plus `rnaseq_r2` when `read_layout=paired` |
| `protein` | `genome_id`, `evidence_type`, `proteins_faa` |

- Confirm no RNA rows contain comma-separated FASTQ values unless code support has been added.

### 8.2 HPC path/glob validation

Because raw data are not local, path validation must be done on Easley/HPC:

```bash
# Examples only; do not run locally.
test -s /scratch/vzf0010/gen_annot/manifests/genomesheet.tsv
test -s /scratch/vzf0010/gen_annot/manifests/annotationsheet.tsv
test -s /scratch/vzf0010/gen_annot/manifests/functional_annotation.tsv

compgen -G '/scratch/vzf0010/gen_annot/SouthernDog_ZeCe_246ngInput_WGS_02062026/AUJRC018/20260206_0902_MN39112_FBF75076_2b34587c/fastq_pass/*.fastq.gz' >/dev/null
compgen -G '/scratch/vzf0010/gen_annot/SleepyOrange_EuNi_210ngInput_WGS_121725/no_sample_id/20251217_1204_MN39112_FBE88834_65d3aa0d/fastq_pass/*.fastq.gz' >/dev/null
compgen -G '/scratch/vzf0010/gen_annot/04052026_CloudlessSulp_PhSe_247ngInp_WGS/no_sample_id/20260405_1231_MN39112_FBG04915_4c68feca/fastq_pass/*.fastq.gz' >/dev/null
compgen -G '/scratch/vzf0010/gen_annot/BarredYellow_EuDa_master/fastq_combined/*.fastq.gz' >/dev/null
```

### 8.3 Nextflow/config checks

Recommended safe checks:

- `nextflow config` with the intended profile and manifest overrides.
- Workflow parameter printout from `Run_nf_gen-annot.sh` without submitting full jobs, if a dry-run mode exists.
- A no-execution channel validation entrypoint if one is added later.

Do not run assembly or annotation tools until manifest path validation passes.

### 8.4 Per-species dry-run order

Recommended order:

1. `zc_ont_v1`, because existing Zerene functionality must be preserved and has the richest evidence.
2. `ps_ont_v1`, because `Psennae` has three RNA tissues and a separate ONT WGS dataset.
3. `ed_ont_v1`, because `Edaira` has a combined ONT WGS source and two RNA tissues.
4. `so_ont_v1`, because `Anicippe` has three RNA tissues and a separate ONT WGS dataset.

## 9. Human decisions still required

1. Confirm manifest semantics:
   - Should `annotationsheet.tsv` remain the raw evidence manifest?
   - Should `functional_annotation.tsv` remain the comparative/reference/current annotation resource manifest?
   - Is `functional_annotation.xlsx` a source spreadsheet, archival copy, or deprecated?

2. Confirm Zerene RNA row normalization:
   - Split comma-separated 2018 FASTQ lists into multiple rows?
   - Replace with globs where safe?
   - Or update parser support for comma-separated path lists?

3. Confirm sample metadata:
   - Tissue labels.
   - Developmental stage.
   - Sex.
   - Strandedness.
   - Platform names.

4. Confirm whether the OrthoDB Lepidoptera protein resource should be applied to:
   - Zerene only,
   - all four target genomes,
   - or a different subset.

5. Confirm whether any non-Zerene Iso-Seq data exist outside the inspected inventories.

6. Confirm the role, if any, of:

`chicagoLibrary1.final.scaffolds.single-haplotype.snap.md.sorted.bam`

No pipeline use was found during this audit, and it should not be treated as RNA evidence without confirmation.

7. Confirm whether comparative/reference resources in `functional_annotation.tsv` should be used unchanged for all four target species or whether species-specific resource subsets are required.

## Files inspected

Inventory files:

- `codex_data_inventory.txt`
- `codex_fastq_inventory.txt`
- `codex_zerene_rna_inventory.txt`
- `codex_manifest_inventory.txt`

Manifests and spreadsheet:

- `manifests/genomesheet.tsv`
- `manifests/annotationsheet.tsv`
- `manifests/functional_annotation.tsv`
- `manifests/functional_annotation.xlsx`

Workflow and runner code:

- `main.nf`
- `nextflow.config`
- `Run_nf_gen-annot.sh`
- files under `scripts/` searched for manifest, annotation, RNA, Iso-Seq, XLSX, and BAM usage

## Bottom line

- The four ONT genome assembly inputs are already represented in `genomesheet.tsv`.
- The local annotation manifest is incomplete for four-species annotation evidence.
- Existing schemas appear sufficient for the required evidence if RNA FASTQ fields are normalized to one path/glob per field.
- A small parser change may be needed if comma-separated FASTQ lists are retained.
- The functional annotation resource manifest should not be conflated with raw transcript evidence.
- Not all required input paths can be verified locally, but the required WGS and RNA paths can be resolved from the provided inventories. HPC existence checks are still required before execution.

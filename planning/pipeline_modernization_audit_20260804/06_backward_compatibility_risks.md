# Backward Compatibility Risks

## Current Assembly Comparison Runs

`scripts/parallel_assembly_testing.sh` submits multiple current comparison treatments:

- `POLISH_STRATEGY=medaka_only`
- `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=1`
- `POLISH_STRATEGY=racon_medaka,RACON_ROUNDS=2`
- `POLISH_STRATEGY=racon_only,RACON_ROUNDS=1`
- `POLISH_STRATEGY=none`

Risks:

- Renaming `medaka_only` to `medaka` or `racon_only` to `racon` without aliases would break old commands.
- Changing `racon_rounds` default or Racon output names would break comparison manifests.
- Promoting hifiasm to final would invalidate comparison semantics.
- Changing `assembly_candidate_comparison.tsv` metrics or candidate names may break downstream review.

Mitigation:

- Preserve old polish values as aliases.
- Preserve `assembly_outputs.tsv` schema and stage names for old paths.
- Add new Dorado stages without renumbering old stages.

## Nextflow Resume

Current wrapper isolates `NXF_CACHE_DIR` and `NXF_WORK` under `runs/<run_tag>`. Risks:

- Changing process names invalidates Nextflow cache hashes.
- Changing script blocks invalidates process cache hashes, even if behavior is equivalent.
- Changing run-tag or outdir defaults breaks resume and import paths.
- External EGAPx/BRAKER4 workflows have independent resume state that cannot be controlled by parent `-resume`.

Mitigation:

- Avoid process renames in the first modernization patches.
- Keep wrapper run scoping unchanged.
- Treat EGAPx/BRAKER4 as handoff/import first.

## Run Directory Layout

Required layout to preserve:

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

Risks:

- `nextflow.config` still hardcodes `/scratch/vzf0010/gen_annot/runs/${params.run_tag}` for trace/report/timeline/DAG. Moving project root or launcher `PROJECT_DIR` can split wrapper and config runtime paths.
- New backend outputs could accidentally publish outside `results/<run_tag>/<genome_id>`.

Mitigation:

- Add new params only after preserving defaults.
- Keep new backend manifests under `manifests/runs/<run_tag>/`.

## Stage Numbering

Current assembly evidence stages:

- `01_flye`
- `01b_hifiasm_ont`
- `02_purge_dups`
- `03_racon`
- `04_medaka`
- `05_assembly_qc`
- `06_mapping_qc`

Risks:

- Medaka-only default makes `03_racon` absent but `04_medaka` still present.
- Adding Dorado as `04_dorado` would collide with Medaka if not planned.
- Renumbering stages breaks evidence manifests and docs.

Mitigation:

- Keep existing stage names.
- Add Dorado as a new clearly named stage, for example `04b_dorado_polish` or `03b_dorado`, only after deciding graph placement.
- Do not make stage numbers imply canonical order for optional branches.

## Published Output Names

High-risk names:

- `flye/assembly.fasta`
- `purged/purged.fa`
- `racon/racon.fasta`
- `medaka/consensus.fasta`
- `<genome_id>.hifiasm_ont.primary.fa`
- `qc/assembly_basic_stats.tsv`
- `<genome_id>_final_read_mapping_stats_raw.tsv`
- `<genome_id>.softmasked.fa`
- BRAKER3 `braker.gff3`, `braker.gtf`, `augustus.hints.aa`, `augustus.hints.codingseq`

Mitigation:

- Preserve old names for old processes.
- For new backends, add backend-specific names and manifest rows rather than repurposing old names.

## Existing Manifests

Assembly schema:

```text
genome_id, species, run_tag, assembler, polish_strategy, stage, fasta_path, size_bytes, sha256, is_final, created_at
```

Repeat schema:

```text
genome_id, species, run_tag, stage, fasta_path, size_bytes, sha256, is_final, created_at
```

Structural schema:

```text
genome_id, species, run_tag, stage, artifact, path, size_bytes, sha256, is_final, created_at
```

Risks:

- Adding columns may break strict readers.
- Changing `is_final` semantics may cause ambiguous downstream resolution.
- Multiple structural backends cannot all be `is_final=true` if old resolver expects one final set.

Mitigation:

- Keep current manifests unchanged.
- Add a new annotation backend manifest rather than overloading current structural manifest immediately.
- If extending structural manifest, preserve all existing columns and old `braker3` rows.

## BRAKER3 Outputs

Risks:

- Current `STRUCTURAL_OUTPUT_FRAGMENT` assumes a BRAKER3 directory and writes stage `braker3`.
- Functional handoff groups by `stage`; adding `braker4`, `egapx`, or `liftoff` will require explicit selection to avoid ambiguity.
- Existing docs and dsx scripts reference BRAKER3 derivative files.

Mitigation:

- Keep BRAKER3 process and stage.
- Add backend manifest rows with distinct stages.
- Do not mark a backend canonical until reconciliation is explicitly implemented.

## MultiQC

Risks:

- MultiQC report input discovery is filename/path based.
- New stage directories may be ignored unless they emit `*_mqc.tsv`.
- If stage QC filenames change, custom content may miss them.

Mitigation:

- Keep existing `*_mqc.tsv` names.
- Add new backend QC tables with MultiQC-compatible headers.
- Update MultiQC only after tests cover old and new inputs.

## Old Wrapper Commands

Risks:

- `RUN_BRAKER3`, `POLISH_STRATEGY`, `RACON_ROUNDS`, `MEDAKA_MODEL`, `MEDAKA_IMG`, `ENTRY_*`, `RUN_TAG`, and `RESUME` are used in current docs/scripts.
- Adding backend selection could conflict with `MODE=annotation_braker`.

Mitigation:

- Add new env vars without removing old ones.
- Map old `RUN_BRAKER3=true` to backend selection only as a compatibility layer.

## Host And Shell Assumptions

Risks:

- Hardcoded `/home`, `/scratch`, `/mmfs1`, `/tools`, `/cm/shared/apps`.
- `source ~/.bash_profile` in wrapper.
- Direct `module load`.
- Direct `source <eggnog-venv>/bin/activate`.
- Singularity bind lists assume filesystem visibility.

Mitigation:

- Add preflight checks first.
- Move host paths to profile-specific params.
- Avoid changing runtime behavior until current tests finish.

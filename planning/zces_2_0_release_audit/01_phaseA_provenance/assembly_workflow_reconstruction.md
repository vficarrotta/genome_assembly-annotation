# Phase A Assembly Workflow Reconstruction

This is an audit-only reconstruction from repository scripts, manifests, downstream reports, and the four supplied assembly-summary TSVs. No production scripts, FASTAs, annotations, logs, or configuration files were edited.

## Evidence Boundary

The repository contains the pipeline and downstream annotation/curation scripts, but not the raw ONT FASTQs, Nextflow work directories, Flye logs, purge_dups logs, Racon logs, Medaka logs, final FASTA, or checksum output files. Therefore, commands embedded in `main.nf` are confirmed as workflow commands, while the exact expanded runtime command and observed tool versions remain unresolved unless run logs are supplied.

## Chronological Reconstruction

1. Assembly input definition

   `manifests/genomesheet.tsv:2` defines genome id `zc_ont_v1`, species `Zerene_cesonia`, genome-size parameter `350m`, sex `unknown`, and the ONT pass-read glob:

   ```text
   /scratch/vzf0010/gen_annot/SouthernDog_ZeCe_246ngInput_WGS_02062026/AUJRC018/20260206_0902_MN39112_FBF75076_2b34587c/fastq_pass/*.fastq.gz
   ```

   `main.nf:8` states that assembly input is ONT WGS `fastq_pass/*.fastq.gz`. Source sample details such as `SouthernDog_ZeCe`, `246ngInput`, `AUJRC018`, and run `20260206_0902_MN39112_FBF75076_2b34587c` are inferred from path components, not separate metadata. Assembly tissue and extraction protocol were not found.

2. Pipeline launch/configuration

   `Run_nf_gen-annot.sh` wraps a Nextflow run under SLURM. Defaults run from `/scratch/vzf0010/gen_annot` with `main.nf`, `nextflow.config`, profile `slurm`, and output under `/scratch/vzf0010/gen_annot/results` unless overridden.

   `nextflow.config:22-31` sets the core genome-build toggles to run read QC, Flye assembly, purge_dups, polishing, QC, mapping QC, repeat stages, and MultiQC; `run_hifiasm_ont=false`.

3. Read QC

   The workflow parses the ONT glob into `GENOME_READS` at `main.nf:158-184`. `READ_QC` is invoked when `params.run_read_qc` is true (`main.nf:3238-3241`). The read-QC process computes read length summaries and writes `reads.qc/input_fastqs.txt` (`main.nf:317-449`). The supplied external files do not include read-QC outputs.

4. Flye assembly

   `ASSEMBLE_FLYE` is the default assembly branch (`main.nf:453-496`). It loads `python/anaconda/3.11.7`, `minimap2/2.26`, and `samtools/1.19`, prepends `/home/vzf0010/apps/conda_envs/flye_env/bin`, and uses `params.flye_bin`.

   Configured binary:

   ```text
   /home/vzf0010/apps/conda_envs/flye_env/bin/flye
   ```

   Reconstructed command with manifest values and configured CPU count:

   ```bash
   /home/vzf0010/apps/conda_envs/flye_env/bin/flye \
     --nano-hq /scratch/vzf0010/gen_annot/SouthernDog_ZeCe_246ngInput_WGS_02062026/AUJRC018/20260206_0902_MN39112_FBF75076_2b34587c/fastq_pass/*.fastq.gz \
     --genome-size 350m \
     --threads 32 \
     --out-dir flye
   ```

   Flye emits `flye/assembly.fasta`. The pipeline prints `"$FLYE_BIN" --version`, but no run log containing the observed version was present. Assembler is confirmed as Flye; version is unknown.

5. Alternative hifiasm ONT branch

   `HIFIASM_ONT_ASSEMBLE` exists (`main.nf:498-537`) and would emit `${meta.id}.hifiasm_ont.primary.fa` from `${meta.id}.hifiasm_ont.bp.p_ctg.gfa`, but `run_hifiasm_ont=false` in `main.nf:45` and `nextflow.config:31`. This is a documented alternative branch, not confirmed provenance for `zces-2.0`.

6. Haplotig purging / duplication handling

   `PURGE_DUPS_SELF` runs by default after Flye (`main.nf:541-586`, `main.nf:3253-3257`). It copies Flye output to `purged/contigs.fa`, maps ONT reads with minimap2, computes cutoffs with purge_dups utilities, self-aligns split contigs, calls duplicates, and runs `get_seqs -e`.

   Command sequence:

   ```bash
   minimap2 -x map-ont -t ${task.cpus} purged/contigs.fa ${ont_reads.join(' ')} | gzip -c > purged/reads_vs_contigs.paf.gz
   pbcstat purged/reads_vs_contigs.paf.gz
   calcuts PB.stat > purged/cutoffs 2> purged/calcuts.stderr || true
   split_fa purged/contigs.fa > purged/contigs.split.fa
   minimap2 -x asm5 -DP -t ${task.cpus} purged/contigs.split.fa purged/contigs.split.fa | gzip -c > purged/self.paf.gz
   purge_dups -2 -T purged/cutoffs -c PB.base.cov purged/self.paf.gz > purged/dups.bed
   get_seqs -e purged/dups.bed purged/contigs.fa
   ```

   Output is `purged/purged.fa`; `hap.fa` is moved to `purged/hap.fa` if it exists. The pipeline confirms duplication handling with purge_dups, but available files do not provide the duplicate calls, cutoffs, or haplotig FASTA contents.

7. Racon polishing

   `POLISH_RACON` runs after purge_dups when polishing is enabled (`main.nf:590-624`, `main.nf:3259-3264`). It loads `minimap2/2.26` and `racon/1`, concatenates ONT reads to `racon/reads.fastq.gz`, maps reads back to `racon/input.fasta`, and runs one Racon round:

   ```bash
   minimap2 -x map-ont -t ${task.cpus} racon/input.fasta racon/reads.fastq.gz > racon/reads.paf
   racon -t ${task.cpus} racon/reads.fastq.gz racon/reads.paf racon/input.fasta > racon/racon.fasta
   ```

8. Medaka polishing / consensus generation

   `POLISH_MEDAKA` runs one Medaka consensus round after Racon (`main.nf:627-662`). It emits `medaka/consensus.fasta`. The configured `medaka_model` is empty (`nextflow.config:52`), so no explicit `-m` is added unless overridden at runtime.

   Command template:

   ```bash
   singularity exec \
     -B /home -B /scratch -B /mmfs1 -B /tmp \
     /home/vzf0010/apps/containers/medaka/medaka_v2.2.0.sif \
     medaka_consensus \
       -i medaka/reads.fastq.gz \
       -d medaka/input.fasta \
       -o medaka \
       -t ${task.cpus}
   ```

   Note: `main.nf` hardcodes `/home/vzf0010/apps/containers/medaka/medaka_v2.2.0.sif`, while `nextflow.config:60` sets `params.medaka_img` to `/scratch/vzf0010/apps/containers/medaka/medaka_v2.2.0.sif`. The process uses the hardcoded path in `main.nf`.

9. Assembly classification

   The final release FASTA is named `zces-2.0_consensus.fasta` in `manifests/functional_annotation.xlsx` row 7 and in multiple downstream dsx scripts. The workflow also emits `medaka/consensus.fasta`.

   The word `consensus` is confirmed as a filename/output label only. Available evidence does not establish whether the assembly is haploid, collapsed, primary, alternate, or phased. The only explicit `primary` assembly wording is in the disabled hifiasm branch.

10. Contamination filtering

   No contamination filtering process, command, report, or manifest entry was found in the available repository files. Status: unknown.

11. Organellar-sequence handling

   No mitochondrial, chloroplast, plastid, or other organellar filtering/retention policy was found. Status: unknown.

12. Read-mapping validation

   `FINAL_READ_MAPPING_QC` copies the current final assembly to `mapping_qc/${meta.id}.final.fasta` and maps ONT reads with:

   ```bash
   minimap2 -x map-ont --secondary=no -t ${task.cpus} mapping_qc/${meta.id}.final.fasta ${ont_reads.join(' ')} > mapping_qc/${meta.id}.reads_vs_final.primary.paf
   ```

   Supplied external evidence reports:

   ```text
   sample=zc_ont_v1
   total_reads=5887627
   total_read_bases=33306995176
   mapped_reads=5859904
   mapping_rate_percent=99.5291
   aligned_query_bases_primary=32721495140
   aligned_query_bases_percent_of_input=98.2421
   aligned_query_bases_per_assembly_bp=81.2871
   mean_mapq_primary=53.9365
   ```

13. Assembly statistics generation

   `ASSEMBLY_QC` copies the final assembly to `qc/assembly.fasta`, computes basic stats with embedded Python, and optionally runs QUAST, BUSCO with `insecta_odb10`, and seqkit GC summaries if available (`main.nf:665-752`).

   Supplied external assembly stats report:

   ```text
   n_contigs=3837
   total_bp=402542503
   n50=203284
   largest_contig=7984655
   ```

14. Final and downstream artifact names

   The release-level FASTA identified by downstream manifests/scripts is:

   ```text
   /home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta
   ```

   `manifests/functional_annotation.xlsx` row 7 associates this FASTA with:

   ```text
   /home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.gff3
   /home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.gtf
   /home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.aa
   /home/vzf0010/gen_annot_out/zces/out1/zces-2.0_braker.codingseq
   ```

   The direct copy/rename step from `medaka/consensus.fasta` or `qc/assembly.fasta` to `/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta` was not found.

15. Checksums

   Several downstream dsx scripts generate `input_checksums.tsv` and `output_checksums.tsv` using `sha256sum`, but the generated checksum files are not present in this checkout. No checksum for `zces-2.0_consensus.fasta` was available.

# Unresolved Provenance Questions

1. What exact Flye version generated `zces-2.0_consensus.fasta`?

   Needed evidence: `ASSEMBLE_FLYE` `.command.out`, `.command.err`, `.command.log`, Flye log files from the Nextflow work directory, or archived `02_assembly_flye` output. `main.nf:482` prints the version, but no run log was present.

2. What were the exact expanded input FASTQ filenames?

   Needed evidence: `reads.qc/input_fastqs.txt`, Nextflow work metadata, a frozen input manifest, or the `/scratch/.../fastq_pass/` directory listing for:

   ```text
   /scratch/vzf0010/gen_annot/SouthernDog_ZeCe_246ngInput_WGS_02062026/AUJRC018/20260206_0902_MN39112_FBF75076_2b34587c/fastq_pass/*.fastq.gz
   ```

3. What individual/sample metadata, sex, tissue, and extraction method apply to the WGS assembly reads?

   Known: `manifests/genomesheet.tsv` says sex `unknown`, and the path implies `SouthernDog_ZeCe`, `246ngInput`, and `AUJRC018`. Needed evidence: sample sheet, lab notebook, extraction metadata, sequencing submission sheet, or run metadata.

4. Was the runtime command exactly the default workflow command?

   Needed evidence: `Run_nf_gen-annot.sh` submission command, SLURM stdout/stderr, Nextflow `trace.txt`, `.nextflow.log`, and per-task `.command.sh` files. Environment variables could have overridden defaults such as `MEDAKA_MODEL`, `RUN_PURGE_DUPS`, `RUN_POLISH`, or `OUTDIR`.

5. Was `zces-2.0_consensus.fasta` directly copied from `medaka/consensus.fasta`, `qc/assembly.fasta`, or another post-processing step?

   Needed evidence: release packaging script, copy/rename command log, file timestamps, checksums comparing `medaka/consensus.fasta`, `qc/assembly.fasta`, `mapping_qc/zc_ont_v1.final.fasta`, and `/home/vzf0010/gen_annot_out/zces/out1/zces-2.0_consensus.fasta`.

6. Is the assembly haploid, collapsed, primary, phased, or alternate?

   Current evidence supports only the filename/output label `consensus`. Needed evidence: assembly release notes, author decision log, purge_dups interpretation, k-mer/coverage analysis, hifiasm/Flye mode statement, or publication metadata.

7. What purge_dups decisions were made?

   Needed evidence: `purged/cutoffs`, `purged/dups.bed`, `PB.stat`, `PB.base.cov`, `purged/hap.fa`, purge_dups logs, and stage-specific stats before/after purging.

8. Were any contaminant contigs removed?

   No contamination filtering process was found. Needed evidence: BlobToolKit/BlobTools, Kraken, Centrifuge, DIAMOND/BLAST screen, NCBI FCS, VecScreen, manual contig-removal logs, or release notes.

9. How were organellar sequences handled?

   No organellar filtering/retention policy was found. Needed evidence: mitochondrial/plastid screening reports, organellar contig list, contig-removal/retention notes, or final FASTA contig classification.

10. Are assembly checksums available?

   Downstream dsx scripts generate checksum tables when run, but generated `input_checksums.tsv`/`output_checksums.tsv` files were absent. Needed evidence: checksum manifests from dsx runs, release bundle checksums, or direct `sha256sum`/`md5sum` output for `zces-2.0_consensus.fasta` and intermediates.

11. Did optional QUAST, BUSCO, and seqkit GC outputs run successfully?

   `main.nf` runs these only if commands are available. Needed evidence: `qc/quast`, `qc/busco_zc_ont_v1`, `qc/gc_by_contig.tsv`, MultiQC report, or task logs.

12. Did repeat annotation alter the released genome FASTA?

   The workflow includes EDTA and RepeatMasker after assembly, but the identified release FASTA is named consensus and downstream scripts use it as genome FASTA. Needed evidence: repeat-stage outputs, masked FASTA names, and release packaging notes.

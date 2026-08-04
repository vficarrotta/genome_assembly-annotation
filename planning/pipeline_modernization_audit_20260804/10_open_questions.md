# Open Questions

These questions could not be fully resolved from repository inspection alone.

1. What exact Flye 2.9.6 executable or container should be used for the modernization default? Current config points to a local `flye_env` path but repository inspection cannot confirm installed version.

2. What exact Medaka 2.2.2 image path should replace the current `medaka_v2.2.0.sif` default? The intended architecture says Medaka 2.2.2, but the repo points to 2.2.0.

3. Which Dorado polish version, model, device mode, and command line are intended for experimental testing?

4. Does EGAPx support a documented local/no-scheduler execution mode suitable for running inside one parent allocation on the target HPC?

5. What EGAPx output files should be treated as required for import: GFF3, GTF, protein FASTA, CDS FASTA, transcript FASTA, reports, logs, or additional NCBI submission artifacts?

6. What EGAPx cache/work/log layout should be used for backend-run isolation?

7. Does BRAKER4 support a documented local execution mode that will not submit nested SLURM jobs?

8. Which BRAKER4 output filenames are authoritative for GFF3, GTF, protein FASTA, CDS FASTA, transcript FASTA, and QC reports?

9. Should BRAKER3 remain enabled by default during the transition, or should backend execution default to handoff/import only after current tests complete?

10. What old annotation should Liftoff project from, and where are the reference GFF/GTF/protein/CDS files and chromosome/contig mapping rules?

11. What identifier continuity rules should Liftoff enforce, and how should conflicts with EGAPx/BRAKER4 identifiers be represented?

12. Should functional annotation run on every backend track by default, or only on explicitly selected backend tracks?

13. Should dsx-specific functional checks remain in the generic functional pipeline, or move to a Zerene-specific optional report entry?

14. What is the desired schema/versioning policy for adding columns to existing manifests versus creating new manifests?

15. Should `nextflow.config` runtime paths be made relative to `workflow.projectDir` or kept as `/scratch/vzf0010/gen_annot` for Easley production?

16. Are current assembly comparison jobs still running, and which run tags must be protected from cache/process-name changes?

17. Which validation dataset should be used for safe stub/smoke tests without running full biological tools?

18. Should Pfam be implemented as an internal process, imported from external results, or treated as part of EggNOG/Pfam fields already present in reports?

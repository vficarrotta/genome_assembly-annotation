# Assembly Test Summary

This report summarizes discovered outputs only; it does not declare a biologically preferred winner.

## 1. Run Completion Status
| treatment | run_tag | job_id | status |
| --- | --- | --- | --- |
| read_qc_smoke | zc_ont_v1_readqc_20260814_090821 | 5455175 | MISSING |
| medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260814_090821 | 5455176 | MISSING |
| racon1_medaka | zc_ont_v1_racon1_medaka_20260814_090821 | 5455177 | MISSING |
| racon2_medaka | zc_ont_v1_racon2_medaka_20260814_090821 | 5455178 | MISSING |
| racon1_only | zc_ont_v1_racon1_only_20260814_090821 | 5455179 | MISSING |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | 5455180 | MISSING |

## 2. Assembly Statistics
| treatment | candidate | stage | assembly_bp | n_contigs | n50 | sha256 |
| --- | --- | --- | --- | --- | --- | --- |

## 3. Polishing Comparison
| treatment | final_stage | polish_strategy | assembly_bp | n50 |
| --- | --- | --- | --- | --- |

## 4. purge_dups Effect
| treatment | raw_flye_bp | purged_bp | hap_bp | bp_removed | percent_removed | status |
| --- | --- | --- | --- | --- | --- | --- |
| read_qc_smoke | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| medaka_only_plus_hifiasm | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon1_medaka | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon2_medaka | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon1_only | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| purged_unpolished | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |

## 5. Read-Mapping Comparison
| treatment | mapping_rate_percent | aligned_query_bases_percent_of_input | aligned_query_bases_per_assembly_bp |
| --- | --- | --- | --- |

## 6. hifiasm Comparison When Available
No hifiasm-ONT candidate was discovered.

## 7. Duplicated/Identical Candidates
No duplicate SHA256 groups were discovered.

## 8. Missing Metrics Or Incomplete Runs
| treatment | run_tag | stage | status | source_manifest | stage_qc_path | mapping_qc_path |
| --- | --- | --- | --- | --- | --- | --- |
| medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_medaka_hifiasm_20260814_090821\assembly_outputs.tsv | NA | NA |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_purged_unpolished_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon1_medaka | zc_ont_v1_racon1_medaka_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_racon1_medaka_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon1_only | zc_ont_v1_racon1_only_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_racon1_only_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon2_medaka | zc_ont_v1_racon2_medaka_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_racon2_medaka_20260814_090821\assembly_outputs.tsv | NA | NA |
| read_qc_smoke | zc_ont_v1_readqc_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\manifests\runs\zc_ont_v1_readqc_20260814_090821\assembly_outputs.tsv | NA | NA |

## 9. Metric Leaders
- assembly_bp: NA
- n50: NA
- n_contigs: NA
- mapping_rate_percent: NA
- aligned_query_bases_percent_of_input: NA

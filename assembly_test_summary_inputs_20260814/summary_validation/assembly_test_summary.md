# Assembly Test Summary

This report summarizes discovered outputs only; it does not declare a biologically preferred winner.

## 1. Run Completion Status
| treatment | run_tag | job_id | status |
| --- | --- | --- | --- |
| read_qc_smoke | zc_ont_v1_readqc_20260814_090821 | 5455175 | MISSING |
| medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260814_090821 | 5455176 | FAILED |
| racon1_medaka | zc_ont_v1_racon1_medaka_20260814_090821 | 5455177 | FAILED |
| racon2_medaka | zc_ont_v1_racon2_medaka_20260814_090821 | 5455178 | FAILED |
| racon1_only | zc_ont_v1_racon1_only_20260814_090821 | 5455179 | ABORTED |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | 5455180 | COMPLETED |

## 2. Assembly Statistics
| treatment | candidate | stage | assembly_bp | n_contigs | n50 | sha256 |
| --- | --- | --- | --- | --- | --- | --- |
| purged_unpolished | raw_flye | flye | 515141419 | 10464 | 142531 | 6022e39fedb1d9f9c50406563b47671381ce64d2e8701132808718083b74baef |
| purged_unpolished | purged_flye | purged | 408961672 | 3957 | 202327 | a20e4aa081381591fc05d56adb3fa41c5ecbcabc00e8b32591defee3a275e4f6 |
| purged_unpolished | final | final_assembly | 409025644 | NA | NA | a20e4aa081381591fc05d56adb3fa41c5ecbcabc00e8b32591defee3a275e4f6 |

## 3. Polishing Comparison
| treatment | final_stage | polish_strategy | assembly_bp | n50 |
| --- | --- | --- | --- | --- |
| purged_unpolished | final_assembly | none | 409025644 | NA |

## 4. purge_dups Effect
| treatment | raw_flye_bp | purged_bp | hap_bp | bp_removed | percent_removed | status |
| --- | --- | --- | --- | --- | --- | --- |
| read_qc_smoke | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| medaka_only_plus_hifiasm | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon1_medaka | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon2_medaka | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| racon1_only | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| purged_unpolished | 523871892 | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |

## 5. Read-Mapping Comparison
| treatment | mapping_rate_percent | aligned_query_bases_percent_of_input | aligned_query_bases_per_assembly_bp |
| --- | --- | --- | --- |
| purged_unpolished | NA | NA | NA |

## 6. hifiasm Comparison When Available
No hifiasm-ONT candidate was discovered.

## 7. Duplicated/Identical Candidates
| duplicate_group | sha256 | treatment | run_tag | stage |
| --- | --- | --- | --- | --- |
| dup_1 | a20e4aa081381591fc05d56adb3fa41c5ecbcabc00e8b32591defee3a275e4f6 | purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | purged |
| dup_1 | a20e4aa081381591fc05d56adb3fa41c5ecbcabc00e8b32591defee3a275e4f6 | purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | final_assembly |

## 8. Missing Metrics Or Incomplete Runs
| treatment | run_tag | stage | status | source_manifest | stage_qc_path | mapping_qc_path |
| --- | --- | --- | --- | --- | --- | --- |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | flye | AVAILABLE | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_purged_unpolished_20260814_090821\assembly_outputs.tsv | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\results\zc_ont_v1_purged_unpolished_20260814_090821\zc_ont_v1\06_assembly_qc\stage_flye\stage_qc\zc_ont_v1_flye_assembly_stage_stats_raw.tsv | NA |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | purged | AVAILABLE | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_purged_unpolished_20260814_090821\assembly_outputs.tsv | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\results\zc_ont_v1_purged_unpolished_20260814_090821\zc_ont_v1\06_assembly_qc\stage_purged\stage_qc\zc_ont_v1_purged_assembly_stage_stats_raw.tsv | NA |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260814_090821 | final_assembly | AVAILABLE | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_purged_unpolished_20260814_090821\assembly_outputs.tsv | NA | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\results\zc_ont_v1_purged_unpolished_20260814_090821\zc_ont_v1\assembly_stages\06_mapping_qc\zc_ont_v1_final_read_mapping_stats_mqc.tsv |
| medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_medaka_hifiasm_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon1_medaka | zc_ont_v1_racon1_medaka_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_racon1_medaka_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon1_only | zc_ont_v1_racon1_only_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_racon1_only_20260814_090821\assembly_outputs.tsv | NA | NA |
| racon2_medaka | zc_ont_v1_racon2_medaka_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_racon2_medaka_20260814_090821\assembly_outputs.tsv | NA | NA |
| read_qc_smoke | zc_ont_v1_readqc_20260814_090821 | NA | MISSING_ASSEMBLY_MANIFEST | C:\dev\gen_annot\assembly_test_summary_inputs_20260814\manifests\runs\zc_ont_v1_readqc_20260814_090821\assembly_outputs.tsv | NA | NA |

## 9. Metric Leaders
- assembly_bp: purged_unpolished (final_assembly) at 409025644
- n50: NA
- n_contigs: NA
- mapping_rate_percent: NA
- aligned_query_bases_percent_of_input: NA

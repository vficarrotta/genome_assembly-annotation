# Assembly Test Summary

This report summarizes discovered outputs only; it does not declare a biologically preferred winner.

## 1. Run Completion Status
| treatment | run_tag | job_id | status |
| --- | --- | --- | --- |
| read_qc_smoke | zc_ont_v1_readqc_20260817_180603 | 5456697 | COMPLETED |
| medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260817_180603 | 5456698 | COMPLETED |
| racon1_medaka | zc_ont_v1_racon1_medaka_20260817_180603 | 5456699 | COMPLETED |
| racon2_medaka | zc_ont_v1_racon2_medaka_20260817_180603 | 5456700 | COMPLETED |
| racon1_only | zc_ont_v1_racon1_only_20260817_180603 | 5456701 | COMPLETED |
| purged_unpolished | zc_ont_v1_purged_unpolished_20260817_180603 | 5456702 | COMPLETED |

## 2. Assembly Statistics
| treatment | candidate | stage | assembly_bp | n_contigs | n50 | largest_contig | gc_percent | n_percent | sha256 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| medaka_only_plus_hifiasm | raw_flye | flye | 514624870 | 10435 | 141100 | 7974231 | 33.806535 | 0.000000 | f3c898861c9c07e0eec7f6c1fb5c04a05496ed8bf40053961cd77530d6ba926f |
| purged_unpolished | raw_flye | flye | 514796815 | 10454 | 138959 | 12661575 | 33.805926 | 0.000000 | c5aecebade14b5db8dddce6dbba17c22ab7b69886623655d28ea4129eef63a79 |
| racon1_medaka | raw_flye | flye | 511814363 | 10423 | 142084 | 7985095 | 33.811186 | 0.000000 | 184dd6bdc9e3692f5cf10a85132845b1ecf9cf3d9c161b6db1d5c322314c5cb4 |
| racon1_only | raw_flye | flye | 511470539 | 10401 | 141103 | 7974246 | 33.809817 | 0.000000 | 4572c7ca0bc19a374be8826647455d8bb9a68d838e4608e13500b270207c810a |
| racon2_medaka | raw_flye | flye | 514616026 | 10461 | 140500 | 7985096 | 33.806561 | 0.000000 | de0e8eada9fa64d577a7d21d0572a1f229125ac2f9a0c0c93b2cb192e27f5771 |
| medaka_only_plus_hifiasm | hifiasm_ont | hifiasm_primary | 286047517 | 351 | 9648261 | 12724852 | 33.941162 | 0.000000 | ecedfd7e6104be20b34cf653bb0752b9d9484477f9f0f6654b4285c38d541b81 |
| medaka_only_plus_hifiasm | purged_flye | purged | 408797848 | 3945 | 201594 | 7974231 | 33.857796 | 0.000000 | fe14783da1626c432cc5a4cdb687a7781ffcae604b8c5ab1bd749160d7347d45 |
| purged_unpolished | purged_flye | purged | 408784702 | 3968 | 200153 | 12661575 | 33.861426 | 0.000000 | 8a7d14542ac1aa7e425eefe0d29bc5209bdc9703971e77ae6f0bb0bac2d8eea0 |
| racon1_medaka | purged_flye | purged | 403329345 | 3836 | 203572 | 7985095 | 33.868310 | 0.000000 | a718dd90802a163d208d9036ef75c9a2219e2f8ee5d9a8b0f00f07098d5e0e67 |
| racon1_only | purged_flye | purged | 403358966 | 3866 | 203136 | 7974246 | 33.868418 | 0.000000 | 61941d1e9b283f0f568670abb2a507f5da5598e6abd7dde20ab86abc5540de50 |
| racon2_medaka | purged_flye | purged | 405701844 | 3839 | 203398 | 7985096 | 33.860445 | 0.000000 | 5d3912866fa55c601a27de3d1d12fa7149d33acc43e9001912d9044ca10efc4c |
| racon1_medaka | racon_round_1 | racon_round_1 | 402598210 | 3814 | 203397 | 7984577 | 33.779239 | 0.000000 | 29bdb78ff250672b67bedd22f159abce66d6c4ef55254a411004980ebd3f3f1f |
| racon1_only | racon_round_1 | racon_round_1 | 402608881 | 3843 | 203375 | 7973880 | 33.779066 | 0.000000 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e |
| racon2_medaka | racon_round_1 | racon_round_1 | 404970244 | 3817 | 203397 | 7984490 | 33.772393 | 0.000000 | 1218a7c0242b39eaf7a74420cda066c56a056edbb05e4964ba927b6d7a0b09fe |
| racon2_medaka | racon_round_2 | racon_round_2 | 404704519 | 3808 | 202874 | 7984426 | 33.768581 | 0.000000 | 183fed1696e5d5484dd0227cee2102428b5731b2eb7a346554a2e56d8db035f0 |
| racon1_medaka | racon | racon | 402598210 | 3814 | 203397 | 7984577 | 33.779239 | 0.000000 | 29bdb78ff250672b67bedd22f159abce66d6c4ef55254a411004980ebd3f3f1f |
| racon1_only | racon | racon | 402608881 | 3843 | 203375 | 7973880 | 33.779066 | 0.000000 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e |
| racon2_medaka | racon | racon | 404704519 | 3808 | 202874 | 7984426 | 33.768581 | 0.000000 | 183fed1696e5d5484dd0227cee2102428b5731b2eb7a346554a2e56d8db035f0 |
| medaka_only_plus_hifiasm | medaka | medaka | 408758527 | 3945 | 201624 | 7974391 | 33.774388 | 0.000000 | c8e20aef2f5c980b7867d374917cf90d6a29410e3abd334f84f12a9c3e0ec07a |
| racon1_medaka | medaka | medaka | 402664980 | 3814 | 203394 | 7984886 | 33.744988 | 0.000000 | f1f62797c82d8c1ad327200529946ea4f03190ebdee3e19ae7c691aad205a597 |
| racon2_medaka | medaka | medaka | 404797749 | 3808 | 202881 | 7984634 | 33.735372 | 0.000000 | d82498de28fca5ff1d3913dbd10b2e98683d8416bfe5e948bd8b88d3b89910a7 |
| medaka_only_plus_hifiasm | final | final_assembly | 408758527 | 3945 | 201624 | 7974391 | 33.774388 | 0.000000 | c8e20aef2f5c980b7867d374917cf90d6a29410e3abd334f84f12a9c3e0ec07a |
| purged_unpolished | final | final_assembly | 408784702 | 3968 | 200153 | 12661575 | 33.861426 | 0.000000 | 8a7d14542ac1aa7e425eefe0d29bc5209bdc9703971e77ae6f0bb0bac2d8eea0 |
| racon1_medaka | final | final_assembly | 402664980 | 3814 | 203394 | 7984886 | 33.744988 | 0.000000 | f1f62797c82d8c1ad327200529946ea4f03190ebdee3e19ae7c691aad205a597 |
| racon1_only | final | final_assembly | 402608881 | 3843 | 203375 | 7973880 | 33.779066 | 0.000000 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e |
| racon2_medaka | final | final_assembly | 404797749 | 3808 | 202881 | 7984634 | 33.735372 | 0.000000 | d82498de28fca5ff1d3913dbd10b2e98683d8416bfe5e948bd8b88d3b89910a7 |

## 3. Polishing Comparison
| treatment | final_stage | polish_strategy | assembly_bp | n50 |
| --- | --- | --- | --- | --- |
| medaka_only_plus_hifiasm | final_assembly | medaka_only | 408758527 | 201624 |
| purged_unpolished | final_assembly | none | 408784702 | 200153 |
| racon1_medaka | final_assembly | racon_medaka | 402664980 | 203394 |
| racon1_only | final_assembly | racon_only | 402608881 | 203375 |
| racon2_medaka | final_assembly | racon_medaka | 404797749 | 202881 |

## 4. purge_dups Effect
| treatment | raw_flye_bp | purged_bp | hap_bp | bp_removed | percent_removed | status |
| --- | --- | --- | --- | --- | --- | --- |
| read_qc_smoke | NA | NA | NA | NA | NA | MISSING_PURGE_OUTPUT |
| medaka_only_plus_hifiasm | 514624870 | 408797848 | 105827022 | 105827022 | 20.5639 | AVAILABLE |
| racon1_medaka | 511814363 | 403329345 | 108485018 | 108485018 | 21.1962 | AVAILABLE |
| racon2_medaka | 514616026 | 405701844 | 108914182 | 108914182 | 21.1642 | AVAILABLE |
| racon1_only | 511470539 | 403358966 | 108111573 | 108111573 | 21.1374 | AVAILABLE |
| purged_unpolished | 514796815 | 408784702 | 106012113 | 106012113 | 20.5930 | AVAILABLE |

## 5. Read-Mapping Comparison
| treatment | stage | mapping_rate_percent | aligned_query_bases_percent_of_input | aligned_query_bases_per_assembly_bp | mean_mapq_primary |
| --- | --- | --- | --- | --- | --- |
| medaka_only_plus_hifiasm | hifiasm_primary | 99.5258 | 98.3148 | 80.1102 | 53.5412 |
| purged_unpolished | purged | 99.4964 | 98.0883 | 79.9204 | 51.5546 |
| racon1_medaka | racon_round_1 | 99.5297 | 98.2130 | 81.2382 | 53.7652 |
| racon1_only | racon_round_1 | 99.4965 | 98.2090 | 81.2463 | 53.3441 |
| racon2_medaka | racon_round_2 | 99.5218 | 98.1924 | 80.7933 | 53.7469 |

## 6. hifiasm Comparison When Available
| treatment | stage | assembly_bp | n_contigs | n50 | mapping_rate_percent | sha256 |
| --- | --- | --- | --- | --- | --- | --- |
| medaka_only_plus_hifiasm | hifiasm_primary | 286047517 | 351 | 9648261 | 99.5258 | ecedfd7e6104be20b34cf653bb0752b9d9484477f9f0f6654b4285c38d541b81 |

## 7. Duplicated/Identical Candidates
| duplicate_group | sha256 | treatment | run_tag | stage |
| --- | --- | --- | --- | --- |
| dup_3 | 8a7d14542ac1aa7e425eefe0d29bc5209bdc9703971e77ae6f0bb0bac2d8eea0 | purged_unpolished | zc_ont_v1_purged_unpolished_20260817_180603 | purged |
| dup_2 | 29bdb78ff250672b67bedd22f159abce66d6c4ef55254a411004980ebd3f3f1f | racon1_medaka | zc_ont_v1_racon1_medaka_20260817_180603 | racon_round_1 |
| dup_4 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e | racon1_only | zc_ont_v1_racon1_only_20260817_180603 | racon_round_1 |
| dup_1 | 183fed1696e5d5484dd0227cee2102428b5731b2eb7a346554a2e56d8db035f0 | racon2_medaka | zc_ont_v1_racon2_medaka_20260817_180603 | racon_round_2 |
| dup_2 | 29bdb78ff250672b67bedd22f159abce66d6c4ef55254a411004980ebd3f3f1f | racon1_medaka | zc_ont_v1_racon1_medaka_20260817_180603 | racon |
| dup_4 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e | racon1_only | zc_ont_v1_racon1_only_20260817_180603 | racon |
| dup_1 | 183fed1696e5d5484dd0227cee2102428b5731b2eb7a346554a2e56d8db035f0 | racon2_medaka | zc_ont_v1_racon2_medaka_20260817_180603 | racon |
| dup_5 | c8e20aef2f5c980b7867d374917cf90d6a29410e3abd334f84f12a9c3e0ec07a | medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260817_180603 | medaka |
| dup_7 | f1f62797c82d8c1ad327200529946ea4f03190ebdee3e19ae7c691aad205a597 | racon1_medaka | zc_ont_v1_racon1_medaka_20260817_180603 | medaka |
| dup_6 | d82498de28fca5ff1d3913dbd10b2e98683d8416bfe5e948bd8b88d3b89910a7 | racon2_medaka | zc_ont_v1_racon2_medaka_20260817_180603 | medaka |
| dup_5 | c8e20aef2f5c980b7867d374917cf90d6a29410e3abd334f84f12a9c3e0ec07a | medaka_only_plus_hifiasm | zc_ont_v1_medaka_hifiasm_20260817_180603 | final_assembly |
| dup_3 | 8a7d14542ac1aa7e425eefe0d29bc5209bdc9703971e77ae6f0bb0bac2d8eea0 | purged_unpolished | zc_ont_v1_purged_unpolished_20260817_180603 | final_assembly |
| dup_7 | f1f62797c82d8c1ad327200529946ea4f03190ebdee3e19ae7c691aad205a597 | racon1_medaka | zc_ont_v1_racon1_medaka_20260817_180603 | final_assembly |
| dup_4 | 970dca43cf53053343a1e17b043beb6e93612d020de7fba68af979d14c4adf5e | racon1_only | zc_ont_v1_racon1_only_20260817_180603 | final_assembly |
| dup_6 | d82498de28fca5ff1d3913dbd10b2e98683d8416bfe5e948bd8b88d3b89910a7 | racon2_medaka | zc_ont_v1_racon2_medaka_20260817_180603 | final_assembly |

## 8. Missing Metrics Or Incomplete Runs
| treatment | run_tag | stage | status | source_manifest | stage_qc_path | mapping_qc_path |
| --- | --- | --- | --- | --- | --- | --- |
| read_qc_smoke | zc_ont_v1_readqc_20260817_180603 | NA | MISSING_ASSEMBLY_MANIFEST | /mmfs1/scratch/vzf0010/gen_annot/manifests/runs/zc_ont_v1_readqc_20260817_180603/assembly_outputs.tsv | NA | NA |

## 9. Metric Leaders
- assembly_bp: purged_unpolished (final_assembly) at 408784702
- n50: racon1_medaka (final_assembly) at 203394
- n_contigs: racon2_medaka (final_assembly) at 3808
- mapping_rate_percent: NA
- aligned_query_bases_percent_of_input: NA

Per-sequence lengths for downstream distribution/Nx plots are written to `assembly_sequence_lengths.tsv`.

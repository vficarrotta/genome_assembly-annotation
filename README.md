\# Genome Assembly and Annotation Pipeline



This repository contains the working Nextflow pipeline and supporting scripts/manifests used for long-read genome assembly, repeat annotation, structural annotation, and functional annotation of \*Zerene cesonia\* and related Lepidoptera reference resources.



The current committed version represents the full Zerene pipeline state after incorporation of manually curated `dsxA` and `dsxB` gene models and Zerene functional annotation through EggNOG-mapper.



WARNING:

All paths are left intact as examples and must be manually edited to reflect the users directory structure.

Additional effort was necessary to identify Zerene-specific tandem duplication of dsx. This pipeline was successfully used on other pierid genomes without the extra attention.



\## Project status



Species:



\* \*Zerene cesonia\*

\* Assembly label: `zces-2.0`

\* Structural annotation source: BRAKER3 derivative with manually curated `dsxA` / `dsxB` models

\* Functional annotation: EggNOG-mapper run on the full corrected Zerene protein set



Key successful milestones:



\* BRAKER3 structural annotation generated for Zerene

\* `dsxA` and `dsxB` tandem duplicate locus manually reconstructed and validated

\* Curated `dsxA` / `dsxB` models merged into derivative GFF3/GTF/protein/CDS annotation files

\* Functional annotation manifest validated

\* Zerene-only EggNOG functional annotation completed

\* Both `Zces\_curated\_dsxA.t1` and `Zces\_curated\_dsxB.t1` propagated through functional annotation and received EggNOG annotations

\* Final reporting layer added for cleaned EggNOG tables, protein accounting, curated `dsx` summaries, and bundle manifests



\## Repository contents



Typical tracked files include:



```text

main.nf

nextflow.config

Run\_nf\_gen-annot.sh

manifests/

scripts/

README.md

.gitignore

```



Large outputs, raw sequencing data, Nextflow work directories, BAM/FASTQ/FASTA/GFF/GTF files, and database files are intentionally excluded from Git.



\## Major pipeline stages



The pipeline is controlled by `Run\_nf\_gen-annot.sh`, which wraps Nextflow execution and supports mode-based submission through SLURM.



Major modes include:



```text

full

assembly\_only

build\_no\_repeat

zerene\_build\_only

annotation\_prep

annotation\_braker

functional\_phase1

functional\_phase2\_eggnog

functional\_phase3\_summary

```



\### Assembly and structural annotation



Earlier pipeline stages support long-read genome assembly and annotation components including:



\* read QC

\* assembly

\* purge-dups

\* polishing

\* assembly QC

\* repeat annotation

\* evidence preparation

\* BRAKER3 structural annotation



\### Functional annotation Phase 1



Functional Phase 1 is a smoke test. It parses the functional annotation manifest, validates non-NA local paths, skips genome-only rows without protein/CDS FASTAs, and generates protein/CDS FASTA statistics.



Run:



```bash

sbatch --export=ALL,MODE=functional\_phase1 Run\_nf\_gen-annot.sh

```



Expected output:



```text

results/80\_functional\_annotation/90\_phase1\_summary/functional\_phase1\_summary.tsv

```



A successful Zerene-compatible run should report:



```text

overall\_status PASS

missing\_local\_paths 0

```



\### Functional annotation Phase 2



Functional Phase 2 runs EggNOG-mapper on selected species. The default intended scope is Zerene-only.



Run full Zerene functional annotation:



```bash

sbatch --export=ALL,MODE=functional\_phase2\_eggnog,\\

FUNCTIONAL\_SPECIES\_INCLUDE=zerene\_cesonia \\

Run\_nf\_gen-annot.sh

```



Key outputs:



```text

results/80\_functional\_annotation/02\_eggnog/

results/80\_functional\_annotation/90\_phase2\_eggnog\_summary/

results/80\_functional\_annotation/91\_dsx\_propagation\_audit/

results/80\_functional\_annotation/92\_phase2\_summary/

```



Successful full Zerene run:



```text

selected\_sequences\_total        12585

annotation\_rows\_total           12336

dsx\_targets\_checked             2

dsx\_targets\_found\_annotation    2

dsx\_targets\_missing             0

overall\_status                  PASS

```



\### Functional annotation Phase 3



Functional Phase 3 is a reporting-only cleanup layer. It does not rerun EggNOG. It consumes the existing Zerene functional annotation outputs and produces final manuscript/database-oriented tables.



Run:



```bash

sbatch --export=ALL,MODE=functional\_phase3\_summary Run\_nf\_gen-annot.sh

```



Expected output directory:



```text

results/80\_functional\_annotation/99\_final\_summary/zerene\_cesonia/

```



Expected outputs include:



```text

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.eggnog.functional\_annotation.cleaned.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.protein\_annotation\_accounting.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.curated\_dsx\_functional\_summary.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.functional\_category\_summary.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.final\_annotation\_bundle\_manifest.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.FINDINGS.functional\_annotation.txt

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.functional\_phase3\_summary.tsv

zerene\_cesonia.zces-2.0\_braker\_plus\_curated\_dsx.functional\_phase3\_STATUS.txt

```



\## Curated `dsxA` / `dsxB` annotation



The Zerene annotation includes a manually curated derivative of the BRAKER3 structural annotation.



Curated models:



```text

Zces\_curated\_dsxB

&#x20; contig\_9895\_1:136264-137623 (+)

&#x20; compact single-exon partial duplicate

&#x20; protein: Zces\_curated\_dsxB.t1

&#x20; length: 143 aa



Zces\_curated\_dsxA

&#x20; contig\_9895\_1:164984-285720 (+)

&#x20; six-exon full-length model

&#x20; protein: Zces\_curated\_dsxA.t1

&#x20; length: 275 aa

```



The curated models were validated using:



\* same-species Sanger/cDNA evidence

\* STAR RNA-seq evidence

\* Iso-Seq evidence

\* comparative Lepidoptera dsx protein mappings

\* independent genome-based CDS/protein reconstruction

\* PF00751 DM-domain validation

\* EggNOG functional annotation propagation



The original BRAKER3 files were preserved unchanged. The preferred Zerene annotation set is the BRAKER-plus-curated-dsx derivative.



\## Functional annotation manifest



The functional annotation manifest is located at:



```text

manifests/functional\_annotation.tsv

```



Important columns include:



```text

species

assembly\_name

genome\_fasta

gff3

gtf

protein\_fasta

cds\_fasta

functional\_annotation\_tsv

dsxA

dsxB

dsx\_genomic\_region

dsx\_protein\_fasta

dsx\_cds\_fasta

manuscript\_doi

source\_url

resource\_role

notes

```



For Zerene, the manifest should point to the SQ8 BRAKER-plus-curated-dsx files.



\## Toolchain



Core workflow:



\* Nextflow

\* SLURM

\* Bash

\* Python 3.11

\* Conda environments



Genome assembly and annotation tools used across the project include:



\* minimap2

\* samtools

\* seqkit

\* hifiasm

\* purge\_dups

\* medaka

\* BUSCO

\* EDTA

\* RepeatMasker

\* STAR

\* miniprot

\* BRAKER3

\* AUGUSTUS

\* GeneMark

\* HMMER

\* MAFFT

\* EggNOG-mapper

\* DIAMOND



Python packages used in helper scripts include:



\* pandas

\* Biopython

\* gffutils

\* networkx

\* PyYAML

\* openpyxl



Important local environments/paths used on Easley included:



```text

/home/vzf0010/apps/conda\_envs/functional\_annotation

/home/vzf0010/apps/eggnog-venv

/scratch/vzf0010/eggnog\_db

```



EggNOG-mapper should be run with an explicit database directory:



```bash

\--data\_dir /scratch/vzf0010/eggnog\_db

```



\## Typical usage



Run from the project root:



```bash

cd /scratch/vzf0010/gen\_annot

```



Functional Phase 1 smoke test:



```bash

sbatch --export=ALL,MODE=functional\_phase1 Run\_nf\_gen-annot.sh

```



Zerene-only EggNOG functional annotation:



```bash

sbatch --export=ALL,MODE=functional\_phase2\_eggnog,\\

FUNCTIONAL\_SPECIES\_INCLUDE=zerene\_cesonia \\

Run\_nf\_gen-annot.sh

```



Final Zerene reporting layer:



```bash

sbatch --export=ALL,MODE=functional\_phase3\_summary Run\_nf\_gen-annot.sh

```



Resume a run:



```bash

sbatch --export=ALL,RESUME=true,RUN\_TAG=<original\_run\_tag>,MODE=<mode> Run\_nf\_gen-annot.sh

```



\## Notes on Git tracking



This repository should track scripts, manifests, configs, and documentation.



It should not track:



\* raw sequencing reads

\* genome FASTA files

\* GFF3/GTF output annotations

\* BAM/SAM/CRAM files

\* EggNOG database files

\* Pfam database files

\* Nextflow work directories

\* large result directories



Large final outputs should be archived separately on the HPC filesystem and/or appropriate data repositories.




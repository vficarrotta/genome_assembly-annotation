nextflow.enable.dsl=2

/*
  Genome Build: butterfly long-read assembly + repeats + annotation evidence preparation

  Current project assumptions
  ---------------------------
  - Assembly input is ONT WGS (fastq_pass/*.fastq.gz)
  - Annotation evidence can include Iso-Seq, short-read RNA-seq, and protein evidence.

  This workflow is split:
    1) genome build (ONT -> polished/masked assembly)
    2) annotation evidence prep and optional gene prediction

  Notes
  -----
  - The assembly core is runnable with Flye -> purge_dups -> Racon -> Medaka -> QC -> EDTA -> RepeatMasker
  - Annotation is organized as evidence preparation plus optional final gene prediction.
  - STAR is used for short-read RNA-seq evidence.
  - BRAKER3 support is included but controlled by toggles so the evidence branch can be validated first.
*/

params.genomesheet     = params.genomesheet     ?: "${workflow.projectDir}/manifests/genomesheet.tsv"
params.annotationsheet = params.annotationsheet ?: "${workflow.projectDir}/manifests/annotationsheet.tsv"
params.functional_annotationsheet = params.functional_annotationsheet ?: "${workflow.projectDir}/manifests/functional_annotation.tsv"
params.run_tag         = params.run_tag         ?: (System.getenv('RUN_TAG') ?: "unknown_run")
params.outdir          = params.outdir          ?: "${workflow.projectDir}/results/${params.run_tag}"
params.publishMode     = params.publishMode     ?: "copy"

params.run_read_qc        = params.run_read_qc        == null ? true  : params.run_read_qc
params.run_assembly       = params.run_assembly       == null ? true  : params.run_assembly
params.run_purge_dups     = params.run_purge_dups     == null ? true  : params.run_purge_dups
params.run_polish         = params.run_polish         == null ? true  : params.run_polish
params.run_qc             = params.run_qc             == null ? true  : params.run_qc
params.run_assembly_stage_qc = params.run_assembly_stage_qc == null ? true  : params.run_assembly_stage_qc
params.run_mapping_qc     = params.run_mapping_qc     == null ? true  : params.run_mapping_qc
params.retain_assembly_evidence = params.retain_assembly_evidence == null ? true : params.retain_assembly_evidence
params.run_repeat         = params.run_repeat         == null ? true  : params.run_repeat
params.run_annotation     = params.run_annotation     == null ? false : params.run_annotation
params.run_isoseq_evidence = params.run_isoseq_evidence == null ? true  : params.run_isoseq_evidence
params.run_rnaseq_evidence = params.run_rnaseq_evidence == null ? true  : params.run_rnaseq_evidence
params.run_protein_evidence = params.run_protein_evidence == null ? false : params.run_protein_evidence
params.run_braker3        = params.run_braker3        == null ? true : params.run_braker3
params.run_pasa           = params.run_pasa           == null ? false : params.run_pasa
params.run_multiqc        = params.run_multiqc        == null ? true  : params.run_multiqc
params.run_hifiasm_ont    = params.run_hifiasm_ont    == null ? true : params.run_hifiasm_ont
params.run_functional_annotation = params.run_functional_annotation == null ? false : params.run_functional_annotation
params.run_functional_phase1 = params.run_functional_phase1 == null ? true : params.run_functional_phase1
params.run_functional_eggnog = params.run_functional_eggnog == null ? false : params.run_functional_eggnog
params.run_functional_phase2_summary = params.run_functional_phase2_summary == null ? true : params.run_functional_phase2_summary
params.run_functional_phase3_summary = params.run_functional_phase3_summary == null ? false : params.run_functional_phase3_summary

params.busco_lineage      = params.busco_lineage      ?: "insecta_odb10"
params.flye_genome_size   = params.flye_genome_size   ?: null
params.flye_no_alt_contigs = params.flye_no_alt_contigs == null ? false : params.flye_no_alt_contigs
params.polish_strategy    = params.polish_strategy    ?: "racon_medaka"
params.medaka_model       = params.medaka_model       ?: "auto"
params.racon_rounds       = params.racon_rounds       == null ? 1 : params.racon_rounds
params.threads_default    = params.threads_default    ?: 16
params.use_fastq_fail     = params.use_fastq_fail     == null ? false : params.use_fastq_fail
params.annotation_mode    = params.annotation_mode    ?: "evidence_prep"   // evidence_prep for now
params.smoke              = params.smoke              == null ? false : params.smoke
params.smoke_sleep        = params.smoke_sleep        ?: 5
params.edta_img           = params.edta_img           ?: ""
params.edta_phase         = params.edta_phase         ?: "all"
params.edta_sensitive     = params.edta_sensitive     ?: 0
params.edta_overwrite     = params.edta_overwrite     ?: 0
params.flye_bin           = params.flye_bin           ?: ""
params.hifiasm_bin        = params.hifiasm_bin        ?: ""
params.hifiasm_extra_args = params.hifiasm_extra_args ?: "--ont"
params.multiqc_bin        = params.multiqc_bin        ?: ""
params.medaka_img         = params.medaka_img         ?: ""
params.star_bin           = params.star_bin           ?: "STAR"
params.star_index_overhang = params.star_index_overhang ?: 149
params.stringtie_bin      = params.stringtie_bin      ?: "stringtie"
params.gffread_bin        = params.gffread_bin        ?: "gffread"
params.miniprot_bin       = params.miniprot_bin       ?: "miniprot"
params.braker_img         = params.braker_img         ?: "/home/vzf0010/apps/containers/braker3/braker3_latest.sif"
params.braker_use_container = params.braker_use_container == null ? true : params.braker_use_container
params.augustus_config_src = params.augustus_config_src ?: "/scratch/vzf0010/gen_annot/resources/braker3/augustus/config"
params.protein_db_faa     = params.protein_db_faa     ?: "/scratch/vzf0010/gen_annot/resources/orthodb_lepidoptera/orthodb_lepidoptera.faa"
params.functional_python = params.functional_python ?: "/home/vzf0010/apps/conda_envs/functional_annotation/bin/python"
params.functional_seqkit_bin = params.functional_seqkit_bin ?: "seqkit"
params.functional_fail_on_missing = params.functional_fail_on_missing == null ? true : params.functional_fail_on_missing
params.functional_species_include = params.functional_species_include ?: ""
params.functional_eggnog_env = params.functional_eggnog_env ?: "/home/vzf0010/apps/eggnog-venv"
params.functional_eggnog_bin = params.functional_eggnog_bin ?: "/home/vzf0010/apps/eggnog-venv/bin/emapper.py"
params.functional_eggnog_data_dir = params.functional_eggnog_data_dir ?: "/scratch/vzf0010/eggnog_db"
params.functional_eggnog_dmnd_db = params.functional_eggnog_dmnd_db ?: "/scratch/vzf0010/eggnog_db/eggnog_proteins.dmnd"
params.functional_eggnog_extra_args = params.functional_eggnog_extra_args ?: ""
params.functional_eggnog_subset_ids = params.functional_eggnog_subset_ids ?: ""
params.functional_dsx_ids = params.functional_dsx_ids ?: ""
params.functional_require_dsx_propagation = params.functional_require_dsx_propagation == null ? true : params.functional_require_dsx_propagation
params.functional_phase3_species = params.functional_phase3_species ?: ""
params.functional_phase3_eggnog_summary = params.functional_phase3_eggnog_summary ?: "${params.outdir}/80_functional_annotation/90_phase2_eggnog_summary/functional_eggnog_summary.tsv"
params.functional_phase3_eggnog_combined_annotations = params.functional_phase3_eggnog_combined_annotations ?: "${params.outdir}/80_functional_annotation/90_phase2_eggnog_summary/functional_eggnog_combined_annotations.tsv"
params.functional_phase3_dsx_audit = params.functional_phase3_dsx_audit ?: "${params.outdir}/80_functional_annotation/91_dsx_propagation_audit/functional_dsx_propagation_audit.tsv"
params.functional_phase3_phase2_summary = params.functional_phase3_phase2_summary ?: "${params.outdir}/80_functional_annotation/92_phase2_summary/functional_phase2_summary.tsv"
params.functional_phase3_phase1_summary = params.functional_phase3_phase1_summary ?: "${params.outdir}/80_functional_annotation/90_phase1_summary/functional_phase1_summary.tsv"
params.functional_phase3_require_existing = params.functional_phase3_require_existing == null ? true : params.functional_phase3_require_existing
params.entry_genome_fasta = params.entry_genome_fasta ?: ""
params.entry_genome_id    = params.entry_genome_id    ?: ""
params.entry_species      = params.entry_species      ?: "entry_species"
params.entry_genome_size  = params.entry_genome_size  ?: ""
params.entry_sex          = params.entry_sex          ?: "unknown"
params.entry_run_tag      = params.entry_run_tag      ?: ""
params.entry_assembly_stage = params.entry_assembly_stage ?: ""
params.entry_repeat_stage = params.entry_repeat_stage ?: ""
params.entry_annotation_stage = params.entry_annotation_stage ?: ""
params.entry_assembly_manifest = params.entry_assembly_manifest ?: ""
params.entry_repeat_manifest = params.entry_repeat_manifest ?: ""
params.entry_structural_manifest = params.entry_structural_manifest ?: ""
params.entry_gff3 = params.entry_gff3 ?: ""
params.entry_gtf = params.entry_gtf ?: ""
params.entry_protein_fasta = params.entry_protein_fasta ?: ""
params.entry_cds_fasta = params.entry_cds_fasta ?: ""

// --------------------------------------------
// Helpers
// --------------------------------------------
def die(msg) {
  log.error(msg)
  System.exit(1)
}

def readListFromGlob(globPattern, required=true) {
  if(!globPattern) {
    if(required) die("Missing required glob pattern")
    return []
  }
  def matcher = java.nio.file.FileSystems.getDefault().getPathMatcher("glob:${globPattern}")
  def rootDirPath = globPattern.contains('/') ? globPattern.substring(0, globPattern.indexOf('*') >= 0 ? globPattern.substring(0, globPattern.indexOf('*')).lastIndexOf('/') : globPattern.lastIndexOf('/')) : '.'
  if(!rootDirPath) rootDirPath = '/'
  def rootDir = new File(rootDirPath)
  if(!rootDir.exists()) {
    if(required) die("Base directory does not exist for glob: ${globPattern}")
    return []
  }
  def hits = []
  rootDir.eachFileRecurse { f ->
    if(f.isFile() && matcher.matches(f.toPath())) {
      hits << file(f.canonicalPath)
    }
  }
  hits = hits.sort { a, b -> a.toString() <=> b.toString() }
  if(required && hits.isEmpty()) {
    die("No files matched glob: ${globPattern}")
  }
  return hits
}

def parseBoolString(v) {
  if(v == null) return false
  def s = v.toString().trim().toLowerCase()
  return s in ['1','true','t','yes','y']
}

def cleanString(v) {
  return (v ?: '').toString().trim()
}

def isUsableManifestPath(v) {
  def s = cleanString(v)
  if(!s) return false
  return !(s.toLowerCase() in ['na','nan','none','null']) && s != '.'
}

def explicitGenomeChannel(entryName) {
  def fastaPath = cleanString(params.entry_genome_fasta)
  if(!fastaPath) die("ENTRY ${entryName} requires --entry_genome_fasta pointing to an existing genome FASTA")

  def genomeFa = file(fastaPath)
  if(!genomeFa.exists()) die("ENTRY ${entryName} entry_genome_fasta not found: ${fastaPath}")

  def genomeId = cleanString(params.entry_genome_id)
  if(!genomeId) die("ENTRY ${entryName} requires --entry_genome_id for output names and manifest joins")

  def meta = [
    id          : genomeId,
    species     : cleanString(params.entry_species) ?: 'entry_species',
    genome_size : cleanString(params.entry_genome_size),
    sex         : cleanString(params.entry_sex) ?: 'unknown',
    ref_fasta   : fastaPath,
    notes       : "Explicit genome FASTA supplied to ENTRY ${entryName}"
  ]

  return Channel.of(tuple(meta, genomeFa))
}

def readTsvRows(pathObj, entryName) {
  if(!pathObj.exists()) die("ENTRY ${entryName} manifest not found: ${pathObj}")
  def lines = pathObj.readLines().findAll { it.trim() && !it.startsWith('#') }
  if(lines.isEmpty()) die("ENTRY ${entryName} manifest is empty: ${pathObj}")
  def header = lines[0].split('\t', -1).collect { it.trim() }
  return lines.drop(1).collect { line ->
    def fields = line.split('\t', -1)
    def row = [:]
    header.eachWithIndex { h, i -> row[h] = i < fields.size() ? fields[i].trim() : '' }
    row
  }
}

def handoffRows(kind, explicitPath, entryName) {
  def manifestName = "${kind}_outputs.tsv"
  def explicit = cleanString(explicitPath)
  if(explicit) {
    return readTsvRows(file(explicit), entryName)
  }

  def runTag = cleanString(params.entry_run_tag)
  if(runTag) {
    def runManifest = file("${workflow.projectDir}/manifests/runs/${runTag}/${manifestName}")
    return readTsvRows(runManifest, entryName)
  }

  def root = new File("${workflow.projectDir}/manifests/runs")
  if(!root.exists()) die("ENTRY ${entryName} has no explicit manifest and no run manifests directory exists: ${root}")
  def rows = []
  root.eachDir { d ->
    def candidate = new File(d, manifestName)
    if(candidate.exists()) rows.addAll(readTsvRows(file(candidate.canonicalPath), entryName))
  }
  if(rows.isEmpty()) die("ENTRY ${entryName} found no ${manifestName} rows under ${root}; set ENTRY_RUN_TAG or ENTRY_*_MANIFEST")
  return rows
}

def requireExistingPath(pathText, entryName, columnName) {
  def p = file(pathText)
  if(!p.exists()) die("ENTRY ${entryName} resolved ${columnName} does not exist: ${pathText}")
  return p
}

def selectHandoffRow(rows, entryName, stageParam, finalColumnName='is_final') {
  def genomeId = cleanString(params.entry_genome_id)
  def runTag = cleanString(params.entry_run_tag)
  def stage = cleanString(stageParam)
  def selected = rows

  if(genomeId) selected = selected.findAll { it.genome_id == genomeId }
  if(runTag) selected = selected.findAll { it.run_tag == runTag }
  if(stage) selected = selected.findAll { it.stage == stage }
  if(!stage) selected = selected.findAll { (it[finalColumnName] ?: '').toLowerCase() == 'true' }

  if(selected.isEmpty()) die("ENTRY ${entryName} could not resolve a handoff row from genome_id='${genomeId}', run_tag='${runTag}', stage='${stage}'")
  if(selected.size() > 1) die("ENTRY ${entryName} handoff lookup is ambiguous (${selected.size()} rows); set ENTRY_GENOME_ID, ENTRY_RUN_TAG, or stage")
  return selected[0]
}

def assemblyHandoffGenomeChannel(entryName) {
  if(cleanString(params.entry_genome_fasta)) return explicitGenomeChannel(entryName)
  def row = selectHandoffRow(handoffRows('assembly', params.entry_assembly_manifest, entryName), entryName, params.entry_assembly_stage)
  def fasta = requireExistingPath(row.fasta_path, entryName, 'fasta_path')
  def meta = [
    id          : row.genome_id,
    species     : row.species ?: cleanString(params.entry_species) ?: 'entry_species',
    genome_size : cleanString(params.entry_genome_size),
    sex         : cleanString(params.entry_sex) ?: 'unknown',
    ref_fasta   : row.fasta_path,
    notes       : "Resolved from assembly handoff manifest"
  ]
  return Channel.of(tuple(meta, fasta))
}

def repeatHandoffGenomeChannel(entryName) {
  if(cleanString(params.entry_genome_fasta)) return explicitGenomeChannel(entryName)
  def row = selectHandoffRow(handoffRows('repeat', params.entry_repeat_manifest, entryName), entryName, params.entry_repeat_stage)
  def fasta = requireExistingPath(row.fasta_path, entryName, 'fasta_path')
  def meta = [
    id          : row.genome_id,
    species     : row.species ?: cleanString(params.entry_species) ?: 'entry_species',
    genome_size : cleanString(params.entry_genome_size),
    sex         : cleanString(params.entry_sex) ?: 'unknown',
    ref_fasta   : row.fasta_path,
    notes       : "Resolved from repeat handoff manifest"
  ]
  return Channel.of(tuple(meta, fasta))
}

def structuralFunctionalMetaChannel(entryName) {
  def explicit = [
    gff3: cleanString(params.entry_gff3),
    gtf: cleanString(params.entry_gtf),
    protein_fasta: cleanString(params.entry_protein_fasta),
    cds_fasta: cleanString(params.entry_cds_fasta)
  ]

  def meta
  if(explicit.values().every { it }) {
    explicit.each { k, v -> requireExistingPath(v, entryName, k) }
    def genomeId = cleanString(params.entry_genome_id)
    if(!genomeId) die("ENTRY ${entryName} explicit annotation paths require --entry_genome_id")
    meta = [
      species: cleanString(params.entry_species) ?: genomeId,
      assembly_name: genomeId,
      genome_fasta: cleanString(params.entry_genome_fasta),
      gff3: explicit.gff3,
      gtf: explicit.gtf,
      protein_fasta: explicit.protein_fasta,
      cds_fasta: explicit.cds_fasta,
      functional_annotation_tsv: '',
      dsxA: '',
      dsxB: '',
      dsx_genomic_region: '',
      dsx_protein_fasta: '',
      dsx_cds_fasta: '',
      manuscript_doi: '',
      source_url: '',
      resource_role: 'structural_handoff',
      notes: "Explicit annotation products supplied to ENTRY ${entryName}"
    ]
    return Channel.of(meta)
  }

  if(explicit.values().any { it }) {
    die("ENTRY ${entryName} explicit annotation handoff requires all of ENTRY_GFF3, ENTRY_GTF, ENTRY_PROTEIN_FASTA, and ENTRY_CDS_FASTA")
  }

  def rows = handoffRows('structural_annotation', params.entry_structural_manifest, entryName)
  def genomeId = cleanString(params.entry_genome_id)
  def runTag = cleanString(params.entry_run_tag)
  def stage = cleanString(params.entry_annotation_stage)
  def selected = rows
  if(genomeId) selected = selected.findAll { it.genome_id == genomeId }
  if(runTag) selected = selected.findAll { it.run_tag == runTag }
  if(stage) selected = selected.findAll { it.stage == stage }
  selected = selected.findAll { (it.is_final ?: '').toLowerCase() == 'true' }
  if(selected.isEmpty()) die("ENTRY ${entryName} could not resolve annotation products from structural annotation handoff manifests")

  def grouped = selected.groupBy { "${it.genome_id}\t${it.run_tag}\t${it.stage}" }
  def complete = grouped.findAll { key, vals ->
    def artifacts = vals.collect { it.artifact } as Set
    ['gff3','gtf','protein_fasta','cds_fasta'].every { artifacts.contains(it) }
  }
  if(complete.isEmpty()) die("ENTRY ${entryName} found no complete gff3/gtf/protein_fasta/cds_fasta handoff set")
  if(complete.size() > 1) die("ENTRY ${entryName} annotation handoff lookup is ambiguous (${complete.size()} complete sets); set ENTRY_GENOME_ID, ENTRY_RUN_TAG, or ENTRY_ANNOTATION_STAGE")

  def vals = complete.values()[0]
  def byArtifact = vals.collectEntries { [(it.artifact): it] }
  ['gff3','gtf','protein_fasta','cds_fasta'].each { artifact ->
    requireExistingPath(byArtifact[artifact].path, entryName, artifact)
  }
  def first = vals[0]
  meta = [
    species: first.species ?: first.genome_id,
    assembly_name: first.genome_id,
    genome_fasta: '',
    gff3: byArtifact.gff3.path,
    gtf: byArtifact.gtf.path,
    protein_fasta: byArtifact.protein_fasta.path,
    cds_fasta: byArtifact.cds_fasta.path,
    functional_annotation_tsv: '',
    dsxA: '',
    dsxB: '',
    dsx_genomic_region: '',
    dsx_protein_fasta: '',
    dsx_cds_fasta: '',
    manuscript_doi: '',
    source_url: '',
    resource_role: 'structural_handoff',
    notes: "Resolved from structural annotation handoff manifest"
  ]
  return Channel.of(meta)
}

def requireGenomeIdInTsv(pathObj, idColumn, genomeId, entryName) {
  if(!pathObj.exists()) die("ENTRY ${entryName} required manifest not found: ${pathObj}")
  def lines = pathObj.readLines()
  if(lines.isEmpty()) die("ENTRY ${entryName} required manifest is empty: ${pathObj}")
  def header = lines[0].split('\t', -1).collect { it.trim() }
  def idx = header.indexOf(idColumn)
  if(idx < 0) die("ENTRY ${entryName} required manifest ${pathObj} is missing column ${idColumn}")
  def found = lines.drop(1).any { line ->
    def fields = line.split('\t', -1)
    fields.size() > idx && fields[idx].trim() == genomeId
  }
  if(!found) die("ENTRY ${entryName} could not find ${idColumn}=${genomeId} in ${pathObj}")
}

def SUPPORTED_POLISH_STRATEGIES = ['racon_medaka', 'medaka_only', 'racon_only', 'none', 'medaka', 'racon']
def RESERVED_POLISH_STRATEGIES = ['dorado']
def POLISH_STRATEGY_ALIASES = [
  medaka: 'medaka_only',
  racon: 'racon_only'
]
def normalizePolishStrategy = { raw ->
  def supplied = cleanString(raw)
  if(supplied in RESERVED_POLISH_STRATEGIES) {
    die("POLISH_STRATEGY=${supplied} is reserved but is not implemented yet. Dorado polish will be added in Patch 4.")
  }
  if(!(supplied in SUPPORTED_POLISH_STRATEGIES)) {
    die("Invalid polish_strategy '${raw}'. Current supported strategies: ${SUPPORTED_POLISH_STRATEGIES.join(', ')}. Reserved but not yet runnable: ${RESERVED_POLISH_STRATEGIES.join(', ')}")
  }
  return POLISH_STRATEGY_ALIASES.get(supplied, supplied)
}
def EFFECTIVE_POLISH_STRATEGY = normalizePolishStrategy(params.polish_strategy)
log.info "POLISH_STRATEGY supplied=${params.polish_strategy} effective=${EFFECTIVE_POLISH_STRATEGY}"

def RACON_ROUNDS = 0
try {
  RACON_ROUNDS = cleanString(params.racon_rounds) as Integer
} catch(Exception e) {
  die("Invalid racon_rounds '${params.racon_rounds}'. Expected a non-negative integer.")
}
if(RACON_ROUNDS < 0) {
  die("Invalid racon_rounds '${params.racon_rounds}'. Expected a non-negative integer.")
}

// --------------------------------------------
// Input parsing
// --------------------------------------------
// genomesheet.tsv columns (tab-separated; header required)
// genome_id  species  ont_pass_glob  genome_size  sex  ref_fasta  notes
//
// Ex:
// genome_a   Species_one   /path/to/genome_a/fastq_pass/*.fastq.gz   350m   mixed   /path/to/previous_genome_a.fa   ONT build
// genome_b   Species_two   /path/to/genome_b/fastq_pass/*.fastq.gz   350m   mixed   /path/to/previous_genome_b.fa   ONT build

def GENOMESHEET_FILE = file(params.genomesheet)
if( !GENOMESHEET_FILE.exists() ) die("genomesheet not found: ${params.genomesheet}")

Channel
  .of(GENOMESHEET_FILE)
  .splitCsv(sep: '\t', header: true)
  .map { row ->
      def id = (row.genome_id ?: '').trim()
      if(!id) die("genomesheet row missing genome_id")

      def passGlob = (row.ont_pass_glob ?: '').trim()
      if(!passGlob) die("genomesheet row missing ont_pass_glob for ${id}")

      def passReads = readListFromGlob(passGlob, true)

      def meta = [
        id          : id,
        species     : (row.species ?: 'NA').trim(),
        genome_size : (row.genome_size ?: '').trim(),
        sex         : (row.sex ?: 'unknown').trim(),
        ref_fasta   : (row.ref_fasta ?: '').trim(),
        notes       : (row.notes ?: '').trim()
      ]

      tuple(meta, passReads)
  }
  .filter { meta, passReads -> !cleanString(params.entry_genome_id) || meta.id == cleanString(params.entry_genome_id) }
  .set { GENOME_READS }

// annotationsheet.tsv columns (tab-separated; optional file)
// This manifest supports mixed evidence designs while allowing standardized
// short-read RNA-seq evidence for genome-generic runs.
//
// Required core columns:
// genome_id  species  evidence_type  sample_id  run_annotation
//
// Evidence-specific columns, optional where not applicable:
// transcripts_fasta  flnc_bam  rnaseq_r1  rnaseq_r2  proteins_faa
// tissue  developmental_stage  sex  read_layout  strandedness  platform  notes
//
// evidence_type values recognized by this workflow:
//   isoseq              PacBio Iso-Seq / Kinnex transcript FASTA evidence
//   rnaseq_short,rnaseq Illumina short-read RNA-seq evidence, aligned with STAR
//   protein             protein FASTA evidence for homology support/miniprot/BRAKER3
//
// Examples:
// genome_a Species_one isoseq       sample_isoseq /path/transcripts.fa . . . . tissue stage sex NA NA PacBio_Kinnex true Iso-Seq evidence
// genome_a Species_one rnaseq_short sample_rna    . . /path/R1.fq.gz /path/R2.fq.gz . tissue stage sex paired unstranded Illumina true RNA evidence

def ANNOTATIONSHEET_FILE = file(params.annotationsheet)

( ANNOTATIONSHEET_FILE.exists() ? Channel.of(ANNOTATIONSHEET_FILE) : Channel.empty() )
  .splitCsv(sep: '\t', header: true)
  .map { row ->
      def genomeId = (row.genome_id ?: '').trim()
      if(!genomeId) die("annotationsheet row missing genome_id")

      def evType = (row.evidence_type ?: '').trim().toLowerCase()
      if(!evType) die("annotationsheet row missing evidence_type for ${genomeId}")

      def meta = [
        genome_id           : genomeId,
        species             : (row.species ?: 'NA').trim(),
        evidence_type       : evType,
        sample_id           : (row.sample_id ?: 'sample').trim(),
        tissue              : (row.tissue ?: 'NA').trim(),
        developmental_stage : (row.developmental_stage ?: row.dev_stage ?: 'NA').trim(),
        sex                 : (row.sex ?: 'mixed').trim(),
        read_layout         : (row.read_layout ?: 'paired').trim().toLowerCase(),
        strandedness        : (row.strandedness ?: 'unstranded').trim().toLowerCase(),
        platform            : (row.platform ?: 'NA').trim(),
        transcripts_fa      : (row.transcripts_fasta ?: '').trim(),
        flnc_bam            : (row.flnc_bam ?: '').trim(),
        proteins_faa        : (row.proteins_faa ?: '').trim(),
        rnaseq_r1           : (row.rnaseq_r1 ?: '').trim(),
        rnaseq_r2           : (row.rnaseq_r2 ?: '').trim(),
        notes               : (row.notes ?: '').trim(),
        run_annotation      : row.run_annotation == null ? true : parseBoolString(row.run_annotation)
      ]

      tuple(meta.genome_id, meta)
  }
  .set { ANNO_META }

// functional_annotation.tsv columns (tab-separated; optional unless run_functional_annotation=true)
// species  assembly_name  genome_fasta  gff3  gtf  protein_fasta  cds_fasta
// functional_annotation_tsv  dsxA  dsxB  dsx_genomic_region  dsx_protein_fasta
// dsx_cds_fasta  manuscript_doi  source_url  resource_role  notes

// Phase 1 functional annotation uses this manifest only for input validation and
// FASTA statistics. It does not run EggNOG/InterPro/Pfam annotation yet.
def FUNCTIONAL_ANNOTATIONSHEET_FILE = file(params.functional_annotationsheet)
if( params.run_functional_annotation && !FUNCTIONAL_ANNOTATIONSHEET_FILE.exists() ) {
  die("functional_annotationsheet not found: ${params.functional_annotationsheet}")
}

( FUNCTIONAL_ANNOTATIONSHEET_FILE.exists() ? Channel.of(FUNCTIONAL_ANNOTATIONSHEET_FILE) : Channel.empty() )
  .splitCsv(sep: '\t', header: true)
  .map { row ->
      def meta = [
        species                   : cleanString(row.species),
        assembly_name             : cleanString(row.assembly_name),
        genome_fasta              : cleanString(row.genome_fasta),
        gff3                      : cleanString(row.gff3),
        gtf                       : cleanString(row.gtf),
        protein_fasta             : cleanString(row.protein_fasta),
        cds_fasta                 : cleanString(row.cds_fasta),
        functional_annotation_tsv : cleanString(row.functional_annotation_tsv),
        dsxA                      : cleanString(row.dsxA),
        dsxB                      : cleanString(row.dsxB),
        dsx_genomic_region        : cleanString(row.dsx_genomic_region),
        dsx_protein_fasta         : cleanString(row.dsx_protein_fasta),
        dsx_cds_fasta             : cleanString(row.dsx_cds_fasta),
        manuscript_doi            : cleanString(row.manuscript_doi),
        source_url                : cleanString(row.source_url),
        resource_role             : cleanString(row.resource_role),
        notes                     : cleanString(row.notes)
      ]

      if(!meta.species) die("functional_annotation.tsv row missing species")
      if(!meta.assembly_name) meta.assembly_name = meta.species

      meta
  }
  .set { FUNCTIONAL_META }

// Existing Phase 1/2 summary outputs consumed by the Phase 3 reporting layer.
def FUNCTIONAL_PHASE3_EGGNOG_SUMMARY_FILE = file(params.functional_phase3_eggnog_summary)
def FUNCTIONAL_PHASE3_COMBINED_ANNOTATIONS_FILE = file(params.functional_phase3_eggnog_combined_annotations)
def FUNCTIONAL_PHASE3_DSX_AUDIT_FILE = file(params.functional_phase3_dsx_audit)
def FUNCTIONAL_PHASE3_PHASE2_SUMMARY_FILE = file(params.functional_phase3_phase2_summary)
def FUNCTIONAL_PHASE3_PHASE1_SUMMARY_FILE = file(params.functional_phase3_phase1_summary)

if( params.run_functional_annotation && params.run_functional_phase3_summary && params.functional_phase3_require_existing ) {
  [
    FUNCTIONAL_PHASE3_EGGNOG_SUMMARY_FILE,
    FUNCTIONAL_PHASE3_COMBINED_ANNOTATIONS_FILE,
    FUNCTIONAL_PHASE3_DSX_AUDIT_FILE,
    FUNCTIONAL_PHASE3_PHASE2_SUMMARY_FILE,
    FUNCTIONAL_PHASE3_PHASE1_SUMMARY_FILE
  ].each { f ->
    if( !f.exists() ) {
      die("functional Phase 3 required input not found: ${f}")
    }
  }
}

// --------------------------------------------
// Processes
// --------------------------------------------

process READ_QC_RUN {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/01_read_qc" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(ont_reads)

  output:
    tuple val(meta), path("reads.qc"), emit: qc_dir

  script:
  def readsJoined = ont_reads.collect{ it.getName() }.join(' ')
  """
  set -euo pipefail

  module load python/anaconda/3.11.7

  mkdir -p reads.qc

  cat ${ont_reads.join(' ')} > /dev/null

  (zcat -f ${ont_reads.join(' ')} | awk 'NR%4==2{print length(\$0)}' > reads.qc/read_lengths.txt) || true

  python3 - <<'PY' > reads.qc/read_length_summary.tsv || true
import math, statistics
lens=[]
with open('reads.qc/read_lengths.txt') as f:
    for line in f:
        line=line.strip()
        if line:
            lens.append(int(line))
print('metric\tvalue')
if not lens:
    print('n_reads\t0')
    raise SystemExit(0)
lens=sorted(lens, reverse=True)
total=sum(lens)
cs=0
n50=0
for x in lens:
    cs += x
    if cs >= total/2:
        n50 = x
        break
print(f'n_reads\t{len(lens)}')
print(f'total_bp\t{total}')
print(f'mean_len\t{sum(lens)/len(lens):.2f}')
print(f'median_len\t{statistics.median(lens):.2f}')
print(f'n50\t{n50}')
print(f'min_len\t{min(lens)}')
print(f'max_len\t{max(lens)}')
for threshold in [10000, 25000, 50000, 100000]:
    n = sum(1 for x in lens if x >= threshold)
    bp = sum(x for x in lens if x >= threshold)
    print(f'reads_ge_{threshold//1000}kb\t{n}')
    print(f'bases_ge_{threshold//1000}kb\t{bp}')
    print(f'percent_reads_ge_{threshold//1000}kb\t{(n/len(lens)*100):.4f}')
    print(f'percent_bases_ge_{threshold//1000}kb\t{(bp/total*100):.4f}')
PY

  python3 - <<'PY' > reads.qc/${meta.id}_read_length_summary_mqc.tsv || true
import statistics
sample = "${meta.id}"
lens=[]
with open('reads.qc/read_lengths.txt') as f:
    for line in f:
        line=line.strip()
        if line:
            lens.append(int(line))
print("# id: ont_read_length_summary")
print("# section_name: ONT read length summary")
print("# description: Read length metrics computed from staged ONT FASTQ input.")
print("# plot_type: table")
print("sample\tn_reads\ttotal_bp\tmean_len\tmedian_len\tn50\tmin_len\tmax_len\treads_ge_10kb\treads_ge_25kb\treads_ge_50kb\treads_ge_100kb\tpercent_reads_ge_10kb\tpercent_reads_ge_25kb\tpercent_reads_ge_50kb\tpercent_reads_ge_100kb\tpercent_bases_ge_10kb\tpercent_bases_ge_25kb\tpercent_bases_ge_50kb\tpercent_bases_ge_100kb")
if not lens:
    print(f"{sample}\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0")
    raise SystemExit(0)
lens=sorted(lens, reverse=True)
total=sum(lens)
cs=0
n50=0
for x in lens:
    cs += x
    if cs >= total/2:
        n50 = x
        break
thresholds = [10000, 25000, 50000, 100000]
read_counts = [sum(1 for x in lens if x >= t) for t in thresholds]
base_counts = [sum(x for x in lens if x >= t) for t in thresholds]
read_pcts = [(n/len(lens)*100) for n in read_counts]
base_pcts = [(b/total*100) for b in base_counts]
print(f"{sample}\t{len(lens)}\t{total}\t{sum(lens)/len(lens):.2f}\t{statistics.median(lens):.2f}\t{n50}\t{min(lens)}\t{max(lens)}\t" + "\t".join(map(str, read_counts)) + f"\t{read_pcts[0]:.4f}\t{read_pcts[1]:.4f}\t{read_pcts[2]:.4f}\t{read_pcts[3]:.4f}\t{base_pcts[0]:.4f}\t{base_pcts[1]:.4f}\t{base_pcts[2]:.4f}\t{base_pcts[3]:.4f}")
PY

    python3 - <<'PY' > reads.qc/${meta.id}_read_length_distribution_mqc.tsv || true
from pathlib import Path

sample = "${meta.id}"
lengths = []
with open("reads.qc/read_lengths.txt") as f:
    for line in f:
        line = line.strip()
        if line:
            lengths.append(int(line))

# 1 kb bins to 50 kb, then broader long-read bins
bins = []
for start in range(0, 50000, 1000):
    bins.append((start, start + 1000, f"{start//1000}-{(start+1000)//1000}kb"))

for start, end in [
    (50000, 75000),
    (75000, 100000),
    (100000, 150000),
    (150000, 200000),
    (200000, None),
]:
    label = f">={start//1000}kb" if end is None else f"{start//1000}-{end//1000}kb"
    bins.append((start, end, label))

counts = []
for start, end, label in bins:
    if end is None:
        counts.append(sum(1 for x in lengths if x >= start))
    else:
        counts.append(sum(1 for x in lengths if start <= x < end))

print("# id: ont_read_length_distribution")
print("# section_name: ONT read length distribution")
print("# description: Binned ONT read-length distribution computed from all staged FASTQ reads.")
print("# plot_type: linegraph")
print("sample\t" + "\t".join(label for _, _, label in bins))
print(sample + "\t" + "\t".join(map(str, counts)))
PY

  command -v NanoPlot >/dev/null 2>&1 && NanoPlot --fastq ${ont_reads.join(' ')} --outdir reads.qc/nanoplot --threads ${task.cpus} || true

  printf "%s\n" ${readsJoined} > reads.qc/input_fastqs.txt
  """
}

process ASSEMBLE_FLYE {
  tag { meta.id }
  label 'assemble'
  publishDir { "${params.outdir}/${meta.id}/02_assembly_flye" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/01_flye" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(ont_reads)

  output:
    tuple val(meta), path("flye/assembly.fasta"), emit: contigs
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  def gsize = meta.genome_size ? meta.genome_size : (params.flye_genome_size ?: "")
  def gopt  = gsize ? "--genome-size ${gsize}" : ""
  def noAltOpt = parseBoolString(params.flye_no_alt_contigs) ? "--no-alt-contigs" : ""
  def flyeOptionLines = [gopt, noAltOpt].findAll { it }.collect { "    ${it} \\" }.join('\n')
  """
  set -euo pipefail

  module load python/anaconda/3.11.7 || true
  module load minimap2/2.26          || true
  module load samtools/1.19          || true

  export PATH=/home/vzf0010/apps/conda_envs/flye_env/bin:\$PATH

  FLYE_BIN="${params.flye_bin}"
  test -x "\$FLYE_BIN"

  FLYE_TMPDIR="\$(mktemp -d "/tmp/flye_\${SLURM_JOB_ID:-\$\$}_\$\$.XXXXXXXX")"
  cleanup_flye_tmp() {
    if [[ -n "\${FLYE_TMPDIR:-}" && "\$FLYE_TMPDIR" == /tmp/flye_* && -d "\$FLYE_TMPDIR" ]]; then
      rm -rf "\$FLYE_TMPDIR"
    fi
  }
  trap cleanup_flye_tmp EXIT
  export TMPDIR="\$FLYE_TMPDIR"
  export TMP="\$FLYE_TMPDIR"
  export TEMP="\$FLYE_TMPDIR"

  which flye || true
  which minimap2 || true
  which samtools || true
  "\$FLYE_BIN" --version || true

  mkdir -p flye

  echo "ont_reads = ${ont_reads}"
  {
    printf 'export TMPDIR="%s"\\n' "\$FLYE_TMPDIR"
    printf 'export TMP="%s"\\n' "\$FLYE_TMPDIR"
    printf 'export TEMP="%s"\\n' "\$FLYE_TMPDIR"
    cat <<'EOF'
"\$FLYE_BIN" \\
  --nano-hq ${ont_reads.join(' ')} \\
${flyeOptionLines}
  --threads ${task.cpus} \\
  --out-dir flye
EOF
  } > flye/command.sh
  printf 'variable\tvalue\\nTMPDIR\t%s\\nTMP\t%s\\nTEMP\t%s\\n' "\$TMPDIR" "\$TMP" "\$TEMP" > flye/flye_tmpdir.tsv

"\$FLYE_BIN" \\
    --nano-hq ${ont_reads.join(' ')} \\
${flyeOptionLines}
    --threads ${task.cpus} \\
    --out-dir flye

  test -s flye/assembly.fasta

  mkdir -p assembly_evidence
  cp flye/assembly.fasta assembly_evidence/
  cp flye/command.sh assembly_evidence/
  cp flye/flye_tmpdir.tsv assembly_evidence/
  for f in flye/flye.log flye/assembly_info.txt flye/assembly_graph.gfa flye/assembly_graph.gv; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  {
    printf 'tool\tpath\tversion\\n'
    printf 'flye\t%s\t' "\$FLYE_BIN"
    "\$FLYE_BIN" --version 2>&1 | head -n 1 || true
    printf 'minimap2\t%s\t' "\$(command -v minimap2 || true)"
    minimap2 --version 2>&1 | head -n 1 || true
    printf 'samtools\t%s\t' "\$(command -v samtools || true)"
    samtools --version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.01_flye.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "01_flye"
tool = "Flye"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "flye" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}

process HIFIASM_ONT_ASSEMBLE {
  tag { meta.id }
  label 'assemble'
  publishDir { "${params.outdir}/${meta.id}/02_assembly_hifiasm_ont" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/01b_hifiasm_ont" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(ont_reads)

  output:
    tuple val(meta), path("${meta.id}.hifiasm_ont.primary.fa"), emit: primary_fasta
    tuple val(meta), path("hifiasm_out"), emit: hifiasm_dir
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  """
  set -euo pipefail

  HIFIASM_BIN="${params.hifiasm_bin}"
  test -x "\$HIFIASM_BIN"

  mkdir -p hifiasm_out

  cat > hifiasm_out/command.sh <<'EOF'
"\$HIFIASM_BIN" \
  ${params.hifiasm_extra_args} \
  -t ${task.cpus} \
  -o hifiasm_out/${meta.id}.hifiasm_ont \
  ${ont_reads.join(' ')} \
  2> hifiasm_out/${meta.id}.hifiasm_ont.log
EOF

  "\$HIFIASM_BIN" \
    ${params.hifiasm_extra_args} \
    -t ${task.cpus} \
    -o hifiasm_out/${meta.id}.hifiasm_ont \
    ${ont_reads.join(' ')} \
    2> hifiasm_out/${meta.id}.hifiasm_ont.log

  # Primary contig GFA expected from hifiasm.
  GFA="hifiasm_out/${meta.id}.hifiasm_ont.bp.p_ctg.gfa"

  if [[ ! -s "\$GFA" ]]; then
    echo "ERROR: expected primary contig GFA not found: \$GFA" >&2
    echo "Available hifiasm outputs:" >&2
    find hifiasm_out -maxdepth 1 -type f -print >&2
    exit 1
  fi

  awk '/^S/{print ">"\$2"\\n"\$3}' "\$GFA" > ${meta.id}.hifiasm_ont.primary.fa
  test -s ${meta.id}.hifiasm_ont.primary.fa

  mkdir -p assembly_evidence
  cp ${meta.id}.hifiasm_ont.primary.fa assembly_evidence/
  cp hifiasm_out/command.sh assembly_evidence/
  for f in hifiasm_out/*.gfa hifiasm_out/*.log; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  {
    printf 'tool\tpath\tversion\\n'
    printf 'hifiasm\t%s\t' "\$HIFIASM_BIN"
    "\$HIFIASM_BIN" --version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.01b_hifiasm_ont.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "01b_hifiasm_ont"
tool = "hifiasm_ont"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "hifiasm" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}

process PURGE_DUPS_SELF {
  tag { meta.id }
  label 'purge'
  publishDir { "${params.outdir}/${meta.id}/03_purge_dups" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/02_purge_dups" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(contigs), path(ont_reads)

  output:
    tuple val(meta), path("purged/purged.fa"), emit: purged
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  """
  set -euo pipefail
  # module load minimap2/2.26
  export PATH=/home/vzf0010/apps/purge_dups/src:/home/vzf0010/apps/purge_dups/scripts:\$PATH

  echo "=== DEBUG PURGE_DUPS_SELF ==="
  type module || true
  module list || true
  which minimap2 || true
  echo "\$PATH"
  which pbcstat || true
  which calcuts || true
  which split_fa || true
  which purge_dups || true
  which get_seqs || true
  echo "=== DEBUG END ==="

  for tool in minimap2 pbcstat calcuts split_fa purge_dups get_seqs; do
    if ! command -v "\$tool" >/dev/null 2>&1; then
      echo "ERROR: required PURGE_DUPS_SELF tool is not available before starting purge_dups work: \$tool" >&2
      exit 1
    fi
  done

  mkdir -p purged
  cp ${contigs} purged/contigs.fa

  echo "ont_reads = ${ont_reads}"

  minimap2 -x map-ont -t ${task.cpus} purged/contigs.fa ${ont_reads.join(' ')} | gzip -c > purged/reads_vs_contigs.paf.gz
  pbcstat purged/reads_vs_contigs.paf.gz
  if ! calcuts PB.stat > purged/cutoffs 2> purged/calcuts.stderr; then
    echo "ERROR: purge_dups cutoff generation failed; see purged/calcuts.stderr" >&2
    exit 1
  fi
  if [[ ! -s purged/cutoffs ]]; then
    echo "ERROR: purge_dups cutoff generation produced an empty purged/cutoffs file" >&2
    exit 1
  fi

  split_fa purged/contigs.fa > purged/contigs.split.fa
  minimap2 -x asm5 -DP -t ${task.cpus} purged/contigs.split.fa purged/contigs.split.fa | gzip -c > purged/self.paf.gz
  purge_dups -2 -T purged/cutoffs -c PB.base.cov purged/self.paf.gz > purged/dups.bed
  get_seqs -e purged/dups.bed purged/contigs.fa

  test -s purged.fa
  mv purged.fa purged/purged.fa
  [ -s hap.fa ] && mv hap.fa purged/hap.fa || true

  mkdir -p assembly_evidence
  cat > assembly_evidence/command.sh <<'EOF'
minimap2 -x map-ont -t ${task.cpus} purged/contigs.fa ${ont_reads.join(' ')} | gzip -c > purged/reads_vs_contigs.paf.gz
pbcstat purged/reads_vs_contigs.paf.gz
calcuts PB.stat > purged/cutoffs 2> purged/calcuts.stderr
split_fa purged/contigs.fa > purged/contigs.split.fa
minimap2 -x asm5 -DP -t ${task.cpus} purged/contigs.split.fa purged/contigs.split.fa | gzip -c > purged/self.paf.gz
purge_dups -2 -T purged/cutoffs -c PB.base.cov purged/self.paf.gz > purged/dups.bed
get_seqs -e purged/dups.bed purged/contigs.fa
EOF
  for f in PB.stat PB.base.cov purged/cutoffs purged/calcuts.stderr purged/dups.bed purged/purged.fa purged/hap.fa; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  {
    printf 'tool\tpath\tversion\\n'
    for tool in minimap2 pbcstat calcuts split_fa purge_dups get_seqs; do
      tool_path="\$(command -v "\$tool" || true)"
      tool_version="UNKNOWN"
      if [[ "\$tool" == "minimap2" && -n "\$tool_path" ]]; then
        tool_version="\$(minimap2 --version 2>&1 | head -n 1 || true)"
      fi
      printf '%s\t%s\t%s\\n' "\$tool" "\$tool_path" "\$tool_version"
    done
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.02_purge_dups.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "02_purge_dups"
tool = "purge_dups"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "purge_dups" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}

process POLISH_RACON {
  tag { meta.id }
  label 'polish'
  publishDir { "${params.outdir}/${meta.id}/04_polish_racon" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/03_racon" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(asm), path(ont_reads)

  output:
    tuple val(meta), path("racon/racon.fasta"), emit: racon_asm
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files
    path("${meta.id}.racon_rounds.assembly_manifest_fragment.tsv"), emit: round_manifest_fragment

  script:
  def rounds = RACON_ROUNDS
  """
  set -euo pipefail
  module load minimap2/2.26
  module load racon/1

  for tool in minimap2 racon; do
    if ! command -v "\$tool" >/dev/null 2>&1; then
      echo "ERROR: required POLISH_RACON tool is not available after module load: \$tool" >&2
      exit 1
    fi
  done

  mkdir -p racon
  cp ${asm} racon/input.fasta

  echo "=== DEBUG POLISH_RACON ==="
  echo "asm: ${asm}"
  echo "ont_reads: ${ont_reads}"
  echo "racon_rounds: ${rounds}"
  echo "=========================="

  zcat ${ont_reads.join(' ')} | gzip -c > racon/reads.fastq.gz

  test -s racon/reads.fastq.gz

  CURRENT_ASM="racon/input.fasta"
  : > racon/command.sh

  if [[ ${rounds} -eq 0 ]]; then
    echo "cp racon/input.fasta racon/racon.fasta" >> racon/command.sh
    cp racon/input.fasta racon/racon.fasta
  else
    for round in \$(seq 1 ${rounds}); do
      round_dir="racon/round_\${round}"
      mkdir -p "\$round_dir"
      {
        echo "minimap2 -x map-ont -t ${task.cpus} \${CURRENT_ASM} racon/reads.fastq.gz > \${round_dir}/reads.paf"
        echo "racon -t ${task.cpus} racon/reads.fastq.gz \${round_dir}/reads.paf \${CURRENT_ASM} > \${round_dir}/racon.fasta"
      } >> racon/command.sh
      if ! minimap2 -x map-ont -t ${task.cpus} "\$CURRENT_ASM" racon/reads.fastq.gz > "\$round_dir/reads.paf" 2> "\$round_dir/minimap2.stderr"; then
        echo "ERROR: POLISH_RACON minimap2 failed in round \${round}; see \${round_dir}/minimap2.stderr" >&2
        echo "---- \${round_dir}/minimap2.stderr ----" >&2
        tail -n 80 "\$round_dir/minimap2.stderr" >&2 || true
        exit 1
      fi
      if [[ ! -s "\$round_dir/reads.paf" ]]; then
        echo "ERROR: POLISH_RACON minimap2 produced an empty PAF in round \${round}: \${round_dir}/reads.paf" >&2
        exit 1
      fi
      if ! racon -t ${task.cpus} racon/reads.fastq.gz "\$round_dir/reads.paf" "\$CURRENT_ASM" > "\$round_dir/racon.fasta" 2> "\$round_dir/racon.stderr"; then
        echo "ERROR: POLISH_RACON racon failed in round \${round}; see \${round_dir}/racon.stderr" >&2
        echo "---- \${round_dir}/racon.stderr ----" >&2
        tail -n 80 "\$round_dir/racon.stderr" >&2 || true
        exit 1
      fi
      if [[ ! -s "\$round_dir/racon.fasta" ]]; then
        echo "ERROR: POLISH_RACON racon returned success but produced an empty FASTA in round \${round}: \${round_dir}/racon.fasta" >&2
        exit 1
      fi
      cp "\$round_dir/racon.fasta" "racon/racon_round_\${round}.fasta"
      CURRENT_ASM="\$round_dir/racon.fasta"
    done
    cp "\$CURRENT_ASM" racon/racon.fasta
  fi

  test -s racon/racon.fasta

  mkdir -p assembly_evidence
  cp racon/racon.fasta assembly_evidence/
  cp racon/command.sh assembly_evidence/
  for f in racon/racon_round_*.fasta; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  for d in racon/round_*; do
    if [[ -d "\$d" ]]; then
      round_name="\$(basename "\$d")"
      mkdir -p "assembly_evidence/\$round_name"
      for f in "\$d"/reads.paf "\$d"/minimap2.stderr "\$d"/racon.stderr "\$d"/racon.fasta; do
        [[ -e "\$f" ]] && cp "\$f" "assembly_evidence/\$round_name/"
      done
    fi
  done
  printf 'racon_rounds\t%s\\n' "${rounds}" > assembly_evidence/racon_rounds.tsv
  {
    printf 'tool\tpath\tversion\\n'
    printf 'racon\t%s\t' "\$(command -v racon || true)"
    racon --version 2>&1 | head -n 1 || true
    printf 'minimap2\t%s\t' "\$(command -v minimap2 || true)"
    minimap2 --version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.03_racon.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "03_racon"
tool = "Racon"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "racon" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  python3 - "${meta.id}" "${meta.species}" "${params.run_tag}" "${params.polish_strategy}" "${params.outdir}" <<'PY' > ${meta.id}.racon_rounds.assembly_manifest_fragment.tsv
from pathlib import Path
import csv
import hashlib
import sys
from datetime import datetime, timezone

genome_id, species, run_tag, polish_strategy, outdir = sys.argv[1:6]
created_at = datetime.now(timezone.utc).isoformat()

def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

fieldnames = ['genome_id','species','run_tag','assembler','polish_strategy','stage','fasta_path','size_bytes','sha256','is_final','created_at']
rows = []
for path in sorted(Path('racon').glob('racon_round_*.fasta')):
    rows.append({
        'genome_id': genome_id,
        'species': species,
        'run_tag': run_tag,
        'assembler': 'Flye',
        'polish_strategy': polish_strategy,
        'stage': path.stem,
        'fasta_path': str(Path(outdir) / genome_id / 'assembly_stages' / '03_racon' / path.name),
        'size_bytes': str(path.stat().st_size),
        'sha256': sha256(path),
        'is_final': 'false',
        'created_at': created_at,
    })
with open('${meta.id}.racon_rounds.assembly_manifest_fragment.tsv', 'w', newline='') as handle:
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter='\\t', lineterminator='\\n')
    writer.writeheader()
    writer.writerows(rows)
PY
  """
}

process POLISH_MEDAKA {
  tag { meta.id }
  label 'polish'
  publishDir { "${params.outdir}/${meta.id}/05_polish_medaka" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/04_medaka" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(asm), path(ont_reads)

  output:
    tuple val(meta), path("medaka/consensus.fasta"), emit: polished
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  def medakaSif = params.medaka_img
  """
  set -euo pipefail
  module load singularity/3.8.4
  mkdir -p medaka

  MEDAKA_IMG="${medakaSif}"
  REQUESTED_MODEL="${params.medaka_model}"
  if [[ -z "\$MEDAKA_IMG" ]]; then
    echo "ERROR: params.medaka_img is required for Medaka polishing" >&2
    exit 1
  fi
  if [[ ! -r "\$MEDAKA_IMG" ]]; then
    echo "ERROR: Medaka container is not readable: \$MEDAKA_IMG" >&2
    exit 1
  fi
  if ! command -v singularity >/dev/null 2>&1; then
    echo "ERROR: singularity is not available after module load; cannot run Medaka container: \$MEDAKA_IMG" >&2
    exit 1
  fi
  if ! singularity exec -B /home -B /scratch -B /mmfs1 -B /tmp "\$MEDAKA_IMG" medaka --version \
    > medaka/container_preflight.stdout 2> medaka/container_preflight.stderr; then
    echo "ERROR: Medaka container preflight failed for image: \$MEDAKA_IMG" >&2
    echo "---- medaka/container_preflight.stderr ----" >&2
    tail -n 80 medaka/container_preflight.stderr >&2 || true
    exit 1
  fi

  cp ${asm} medaka/input.fasta

  zcat ${ont_reads.join(' ')} | gzip -c > medaka/reads.fastq.gz
  test -s medaka/reads.fastq.gz

  if [[ "\$REQUESTED_MODEL" == "auto" ]]; then
    if ! singularity exec \\
      -B /home -B /scratch -B /mmfs1 -B /tmp \\
      "\$MEDAKA_IMG" \\
      medaka tools resolve_model --auto_model consensus medaka/reads.fastq.gz \\
      > medaka/selected_model.txt 2> medaka/resolve_model.stderr; then
      echo "ERROR: Medaka model auto-resolution failed; see medaka/resolve_model.stderr" >&2
      echo "---- medaka/resolve_model.stderr ----" >&2
      tail -n 80 medaka/resolve_model.stderr >&2 || true
      exit 1
    fi
    SELECTED_MODEL="\$(awk 'NF{last=\$NF} END{print last}' medaka/selected_model.txt)"
    if [[ -z "\$SELECTED_MODEL" ]]; then
      echo "ERROR: Medaka model auto-resolution produced an empty model; see medaka/selected_model.txt and medaka/resolve_model.stderr" >&2
      exit 1
    fi
  else
    SELECTED_MODEL="\$REQUESTED_MODEL"
    printf '%s\\n' "\$SELECTED_MODEL" > medaka/selected_model.txt
    : > medaka/resolve_model.stderr
  fi

  cat > medaka/command.sh <<EOF
singularity exec \\
  -B /home -B /scratch -B /mmfs1 -B /tmp \\
  "\$MEDAKA_IMG" \\
    medaka_consensus \\
      -i medaka/reads.fastq.gz \\
      -d medaka/input.fasta \\
      -o medaka \\
      -t ${task.cpus} \\
      -m "\$SELECTED_MODEL" \\
      2> medaka/medaka_consensus.stderr
EOF

  if ! singularity exec \
    -B /home -B /scratch -B /mmfs1 -B /tmp \
    "\$MEDAKA_IMG" \
    medaka_consensus \
      -i medaka/reads.fastq.gz \
      -d medaka/input.fasta \
      -o medaka \
      -t ${task.cpus} \
      -m "\$SELECTED_MODEL" \
      2> medaka/medaka_consensus.stderr; then
    echo "ERROR: medaka_consensus failed; see medaka/medaka_consensus.stderr" >&2
    echo "---- medaka/medaka_consensus.stderr ----" >&2
    tail -n 80 medaka/medaka_consensus.stderr >&2 || true
    exit 1
  fi

  test -s medaka/consensus.fasta

  mkdir -p assembly_evidence
  cp medaka/consensus.fasta assembly_evidence/
  cp medaka/command.sh assembly_evidence/
  cp medaka/container_preflight.stdout assembly_evidence/
  cp medaka/container_preflight.stderr assembly_evidence/
  cp medaka/selected_model.txt assembly_evidence/
  cp medaka/resolve_model.stderr assembly_evidence/
  cp medaka/medaka_consensus.stderr assembly_evidence/
  for f in medaka/*.log medaka/*.txt medaka/*.stderr medaka/*.out; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  {
    printf 'tool\tpath\tversion\\n'
    printf 'medaka\t%s\t' "\$MEDAKA_IMG"
    singularity exec -B /home -B /scratch -B /mmfs1 -B /tmp "\$MEDAKA_IMG" medaka --version 2>&1 | head -n 1 || true
    printf 'singularity\t%s\t' "\$(command -v singularity || true)"
    singularity --version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.04_medaka.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "04_medaka"
tool = "Medaka"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "medaka" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}

process ASSEMBLY_QC_RUN {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/06_assembly_qc" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/05_assembly_qc" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(asm)

  output:
    tuple val(meta), path("qc"), emit: qc_out
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  """
  set -euo pipefail
  module load python/anaconda/3.11.7
  mkdir -p qc
  cp ${asm} qc/assembly.fasta

  python3 - <<'PY' > qc/assembly_basic_stats.tsv
from pathlib import Path
seq=''
lengths=[]
with open('qc/assembly.fasta') as f:
    for line in f:
        if line.startswith('>'):
            if seq:
                lengths.append(len(seq))
                seq=''
        else:
            seq += line.strip()
if seq:
    lengths.append(len(seq))
lengths=sorted(lengths, reverse=True)
print('metric\tvalue')
if not lengths:
    print('n_contigs\t0')
    raise SystemExit(0)
total=sum(lengths)
cs=0
n50=0
for x in lengths:
    cs += x
    if cs >= total/2:
        n50 = x
        break
print(f'n_contigs\t{len(lengths)}')
print(f'total_bp\t{total}')
print(f'n50\t{n50}')
print(f'largest_contig\t{max(lengths)}')
PY

  python3 - <<'PY' > qc/${meta.id}_assembly_basic_stats_mqc.tsv
seq=''
lengths=[]
sample = "${meta.id}"
with open('qc/assembly.fasta') as f:
    for line in f:
        if line.startswith('>'):
            if seq:
                lengths.append(len(seq))
                seq=''
        else:
            seq += line.strip()
if seq:
    lengths.append(len(seq))
lengths=sorted(lengths, reverse=True)
print("# id: assembly_basic_stats")
print("# section_name: Assembly basic stats")
print("# description: Basic contiguity metrics computed from the polished assembly FASTA.")
print("# plot_type: table")
print("sample\tn_contigs\ttotal_bp\tn50\tlargest_contig")
if not lengths:
    print(f"{sample}\t0\t0\t0\t0")
    raise SystemExit(0)
total=sum(lengths)
cs=0
n50=0
for x in lengths:
    cs += x
    if cs >= total/2:
        n50 = x
        break
print(f"{sample}\t{len(lengths)}\t{total}\t{n50}\t{max(lengths)}")
PY

  command -v quast.py >/dev/null 2>&1 && quast.py qc/assembly.fasta -o qc/quast -t ${task.cpus} || true
  command -v busco >/dev/null 2>&1 && busco -i qc/assembly.fasta -m genome -l ${params.busco_lineage} -o busco_${meta.id} -c ${task.cpus} --out_path qc || true
  command -v seqkit >/dev/null 2>&1 && seqkit fx2tab -n -i -g qc/assembly.fasta > qc/gc_by_contig.tsv || true

  mkdir -p assembly_evidence
  cp qc/assembly.fasta assembly_evidence/
  cp qc/assembly_basic_stats.tsv assembly_evidence/
  cp qc/${meta.id}_assembly_basic_stats_mqc.tsv assembly_evidence/
  for f in qc/gc_by_contig.tsv; do
    [[ -e "\$f" ]] && cp "\$f" assembly_evidence/
  done
  for d in qc/quast qc/busco_${meta.id}; do
    [[ -e "\$d" ]] && cp -a "\$d" assembly_evidence/
  done
  {
    printf 'tool\tpath\tversion\\n'
    printf 'python3\t%s\t' "\$(command -v python3 || true)"
    python3 --version 2>&1 | head -n 1 || true
    printf 'quast.py\t%s\t' "\$(command -v quast.py || true)"
    quast.py --version 2>&1 | head -n 1 || true
    printf 'busco\t%s\t' "\$(command -v busco || true)"
    busco --version 2>&1 | head -n 1 || true
    printf 'seqkit\t%s\t' "\$(command -v seqkit || true)"
    seqkit version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.05_assembly_qc.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "05_assembly_qc"
tool = "assembly_qc"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "python3" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}


process ASSEMBLY_STAGE_QC {
  tag { "${meta.id}:${stage}" }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/06_assembly_qc/stage_${stage}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), val(stage), path(asm)

  output:
    tuple val(meta), val(stage), path("stage_qc"), emit: stage_qc

  script:
  """
  set -euo pipefail
  module load python/anaconda/3.11.7 || true
  mkdir -p stage_qc
  cp ${asm} stage_qc/${meta.id}.${stage}.fasta

  python3 - <<'PY' > stage_qc/${meta.id}_${stage}_assembly_stage_stats_raw.tsv
from pathlib import Path
genome_id = "${meta.id}"
stage = "${stage}"
sample = f"{genome_id}_{stage}"
fasta = Path("stage_qc/${meta.id}.${stage}.fasta")
lengths=[]
gc=0
n_count=0
total=0
seq=[]
def flush(seq):
    global gc, n_count, total
    if not seq:
        return
    s=''.join(seq).upper()
    lengths.append(len(s))
    total += len(s)
    gc += s.count('G') + s.count('C')
    n_count += s.count('N')
with fasta.open() as f:
    for line in f:
        line=line.strip()
        if not line:
            continue
        if line.startswith('>'):
            flush(seq)
            seq=[]
        else:
            seq.append(line)
flush(seq)
lengths=sorted(lengths, reverse=True)
def nx_lx(frac):
    if not lengths or total == 0:
        return 0,0
    threshold = total * frac
    cs=0
    for i,x in enumerate(lengths, 1):
        cs += x
        if cs >= threshold:
            return x,i
    return 0,0
n50,l50=nx_lx(0.5)
n90,l90=nx_lx(0.9)
counts={
    'contigs_ge_1kb': sum(1 for x in lengths if x >= 1000),
    'contigs_ge_10kb': sum(1 for x in lengths if x >= 10000),
    'contigs_ge_100kb': sum(1 for x in lengths if x >= 100000),
    'contigs_ge_1Mb': sum(1 for x in lengths if x >= 1000000),
}
print('sample\tgenome_id\tstage\tn_contigs\ttotal_bp\tlargest_contig\tn50\tl50\tn90\tl90\tgc_percent\tn_count\tpercent_n\tcontigs_ge_1kb\tcontigs_ge_10kb\tcontigs_ge_100kb\tcontigs_ge_1Mb\tcontigs_per_mb')
if not lengths:
    print(f'{sample}\t{genome_id}\t{stage}\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0')
else:
    gc_pct = (gc / total * 100) if total else 0
    n_pct = (n_count / total * 100) if total else 0
    contigs_per_mb = len(lengths) / (total / 1_000_000) if total else 0
    print(f'{sample}\t{genome_id}\t{stage}\t{len(lengths)}\t{total}\t{lengths[0]}\t{n50}\t{l50}\t{n90}\t{l90}\t{gc_pct:.4f}\t{n_count}\t{n_pct:.6f}\t{counts["contigs_ge_1kb"]}\t{counts["contigs_ge_10kb"]}\t{counts["contigs_ge_100kb"]}\t{counts["contigs_ge_1Mb"]}\t{contigs_per_mb:.4f}')
PY

  python3 - <<'PY'
from pathlib import Path
raw = Path("stage_qc/${meta.id}_${stage}_assembly_stage_stats_raw.tsv")
out = Path("stage_qc/${meta.id}_${stage}_assembly_stage_stats_mqc.tsv")
text = raw.read_text().strip().splitlines()
with out.open('w') as f:
    print('# id: assembly_stage_stats', file=f)
    print('# section_name: Assembly stage stats', file=f)
    print('# description: Per-stage assembly contiguity, GC, N-content, and contig size-bin metrics.', file=f)
    print('# plot_type: table', file=f)
    for line in text:
        print(line, file=f)
PY
  """
}

process FINAL_READ_MAPPING_QC {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/06_assembly_qc/final_read_mapping" }, mode: params.publishMode, overwrite: true
  publishDir { "${params.outdir}/${meta.id}/assembly_stages/06_mapping_qc" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence,
    pattern: "assembly_evidence/*",
    saveAs: { filename -> filename.replaceFirst(/^assembly_evidence\//, '') }

  input:
    tuple val(meta), path(asm), path(ont_reads)

  output:
    tuple val(meta), path("mapping_qc"), emit: mapping_qc
    tuple val(meta), path("assembly_evidence/*"), emit: evidence_files

  script:
  def readsForPython = ont_reads.collect { it.toString() }.join(' ')
  """
  set -euo pipefail
  module load minimap2/2.26 || true
  module load python/anaconda/3.11.7 || true
  mkdir -p mapping_qc
  cp ${asm} mapping_qc/${meta.id}.final.fasta

  cat > mapping_qc/command.sh <<'EOF'
minimap2 -x map-ont --secondary=no -t ${task.cpus} mapping_qc/${meta.id}.final.fasta ${ont_reads.join(' ')} > mapping_qc/${meta.id}.reads_vs_final.primary.paf
EOF
  minimap2 -x map-ont --secondary=no -t ${task.cpus} mapping_qc/${meta.id}.final.fasta ${ont_reads.join(' ')} > mapping_qc/${meta.id}.reads_vs_final.primary.paf 2> mapping_qc/minimap2.stderr

  python3 - <<'PY' > mapping_qc/${meta.id}_final_read_mapping_stats_raw.tsv
import gzip
from pathlib import Path
sample = "${meta.id}"
reads = "${readsForPython}".split()
paf = Path("mapping_qc/${meta.id}.reads_vs_final.primary.paf")
fasta = Path("mapping_qc/${meta.id}.final.fasta")

def opengz(path):
    return gzip.open(path, 'rt') if str(path).endswith('.gz') else open(path)

total_reads=0
total_bases=0
for fq in reads:
    with opengz(fq) as h:
        for i,line in enumerate(h):
            if i % 4 == 1:
                total_reads += 1
                total_bases += len(line.strip())

assembly_bp=0
with fasta.open() as h:
    for line in h:
        if not line.startswith('>'):
            assembly_bp += len(line.strip())

mapped_reads=set()
aligned_bases=0
mapq_values=[]
with paf.open() as h:
    for line in h:
        if not line.strip():
            continue
        fields=line.strip().split('\t')
        if len(fields) < 12:
            continue
        qname=fields[0]
        qstart=int(fields[2]); qend=int(fields[3])
        mapq=int(fields[11])
        mapped_reads.add(qname)
        aligned_bases += max(0, qend-qstart)
        mapq_values.append(mapq)

mapped_n=len(mapped_reads)
mapping_rate = mapped_n / total_reads * 100 if total_reads else 0
aligned_vs_input = aligned_bases / total_bases * 100 if total_bases else 0
aligned_vs_assembly = aligned_bases / assembly_bp if assembly_bp else 0
mean_mapq = sum(mapq_values) / len(mapq_values) if mapq_values else 0
print('sample\ttotal_reads\ttotal_read_bases\tmapped_reads\tmapping_rate_percent\taligned_query_bases_primary\taligned_query_bases_percent_of_input\taligned_query_bases_per_assembly_bp\tmean_mapq_primary')
print(f'{sample}\t{total_reads}\t{total_bases}\t{mapped_n}\t{mapping_rate:.4f}\t{aligned_bases}\t{aligned_vs_input:.4f}\t{aligned_vs_assembly:.4f}\t{mean_mapq:.4f}')
PY

  python3 - <<'PY'
from pathlib import Path
raw = Path("mapping_qc/${meta.id}_final_read_mapping_stats_raw.tsv")
out = Path("mapping_qc/${meta.id}_final_read_mapping_stats_mqc.tsv")
text = raw.read_text().strip().splitlines()
with out.open('w') as f:
    print('# id: final_read_mapping_stats', file=f)
    print('# section_name: Final read-to-assembly mapping stats', file=f)
    print('# description: ONT reads mapped back to the final assembly with minimap2 --secondary=no; useful for mapping rate and rough effective coverage.', file=f)
    print('# plot_type: table', file=f)
    for line in text:
        print(line, file=f)
PY

  mkdir -p assembly_evidence
  cp mapping_qc/${meta.id}.final.fasta assembly_evidence/
  cp mapping_qc/${meta.id}_final_read_mapping_stats_raw.tsv assembly_evidence/
  cp mapping_qc/${meta.id}_final_read_mapping_stats_mqc.tsv assembly_evidence/
  cp mapping_qc/command.sh assembly_evidence/
  [[ -e mapping_qc/minimap2.stderr ]] && cp mapping_qc/minimap2.stderr assembly_evidence/
  {
    printf 'tool\tpath\tversion\\n'
    printf 'minimap2\t%s\t' "\$(command -v minimap2 || true)"
    minimap2 --version 2>&1 | head -n 1 || true
    printf 'python3\t%s\t' "\$(command -v python3 || true)"
    python3 --version 2>&1 | head -n 1 || true
  } > assembly_evidence/tool_versions.tsv
  python3 - <<'PY' > assembly_evidence/${meta.id}.06_mapping_qc.artifacts.tsv
from pathlib import Path
import hashlib

root = Path("assembly_evidence")
stage = "06_mapping_qc"
tool = "minimap2"
version = "UNKNOWN"
tv = root / "tool_versions.tsv"
if tv.exists():
    for line in tv.read_text().splitlines()[1:]:
        fields = line.split("\t")
        if fields and fields[0] == "minimap2" and len(fields) >= 3 and fields[2].strip():
            version = fields[2].strip()
            break

def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

print("stage\tartifact\trelative_path\tsize\tSHA256\ttool\ttool_version")
for path in sorted(root.rglob("*")):
    if not path.is_file() or path.name.endswith(".artifacts.tsv"):
        continue
    rel = path.relative_to(root).as_posix()
    print(f"{stage}\t{rel}\t{stage}/{rel}\t{path.stat().st_size}\t{sha256(path)}\t{tool}\t{version}")
PY
  """
}

process ASSEMBLY_EVIDENCE_MANIFEST {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/assembly_stages" },
    mode: params.publishMode,
    overwrite: true,
    enabled: params.retain_assembly_evidence

  input:
    tuple val(meta), path(stage_manifests)

  output:
    tuple val(meta), path("${meta.id}.assembly_artifacts.tsv"), emit: manifest

  script:
  """
  set -euo pipefail
  python3 - <<'PY' > ${meta.id}.assembly_artifacts.tsv
from pathlib import Path

manifests = sorted(Path(".").glob("*.artifacts.tsv"))
header = None
rows = []
for path in manifests:
    lines = path.read_text().splitlines()
    if not lines:
        continue
    if header is None:
        header = lines[0]
    for line in lines[1:]:
        if line:
            rows.append(line)

print(header or "stage\\tartifact\\trelative_path\\tsize\\tSHA256\\ttool\\ttool_version")
for row in sorted(rows, key=lambda x: x.split("\\t")[:3]):
    print(row)
PY
  """
}

process ASSEMBLY_STAGE_QC_HIFIASM {
  tag { "${meta.id}:${stage}" }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/06_assembly_qc/hifiasm_stage_${stage}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), val(stage), path(asm)

  output:
    tuple val(meta), val(stage), path("stage_qc"), emit: stage_qc

  script:
  """
  set -euo pipefail
  module load python/anaconda/3.11.7 || true
  mkdir -p stage_qc
  cp ${asm} stage_qc/${meta.id}.${stage}.fasta

  python3 - <<'PY' > stage_qc/${meta.id}_${stage}_assembly_stage_stats_raw.tsv
from pathlib import Path
genome_id = "${meta.id}"
stage = "${stage}"
sample = f"{genome_id}_{stage}"
fasta = Path("stage_qc/${meta.id}.${stage}.fasta")
lengths=[]
gc=0
n_count=0
total=0
seq=[]
def flush(seq):
    global gc, n_count, total
    if not seq:
        return
    s=''.join(seq).upper()
    lengths.append(len(s))
    total += len(s)
    gc += s.count('G') + s.count('C')
    n_count += s.count('N')
with fasta.open() as f:
    for line in f:
        line=line.strip()
        if not line:
            continue
        if line.startswith('>'):
            flush(seq)
            seq=[]
        else:
            seq.append(line)
flush(seq)
lengths=sorted(lengths, reverse=True)
def nx_lx(frac):
    if not lengths or total == 0:
        return 0,0
    threshold = total * frac
    cs=0
    for i,x in enumerate(lengths, 1):
        cs += x
        if cs >= threshold:
            return x,i
    return 0,0
n50,l50=nx_lx(0.5)
n90,l90=nx_lx(0.9)
counts={
    'contigs_ge_1kb': sum(1 for x in lengths if x >= 1000),
    'contigs_ge_10kb': sum(1 for x in lengths if x >= 10000),
    'contigs_ge_100kb': sum(1 for x in lengths if x >= 100000),
    'contigs_ge_1Mb': sum(1 for x in lengths if x >= 1000000),
}
print('sample\tgenome_id\tstage\tn_contigs\ttotal_bp\tlargest_contig\tn50\tl50\tn90\tl90\tgc_percent\tn_count\tpercent_n\tcontigs_ge_1kb\tcontigs_ge_10kb\tcontigs_ge_100kb\tcontigs_ge_1Mb\tcontigs_per_mb')
if not lengths:
    print(f'{sample}\t{genome_id}\t{stage}\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0\t0')
else:
    gc_pct = (gc / total * 100) if total else 0
    n_pct = (n_count / total * 100) if total else 0
    contigs_per_mb = len(lengths) / (total / 1_000_000) if total else 0
    print(f'{sample}\t{genome_id}\t{stage}\t{len(lengths)}\t{total}\t{lengths[0]}\t{n50}\t{l50}\t{n90}\t{l90}\t{gc_pct:.4f}\t{n_count}\t{n_pct:.6f}\t{counts["contigs_ge_1kb"]}\t{counts["contigs_ge_10kb"]}\t{counts["contigs_ge_100kb"]}\t{counts["contigs_ge_1Mb"]}\t{contigs_per_mb:.4f}')
PY

  python3 - <<'PY'
from pathlib import Path
raw = Path("stage_qc/${meta.id}_${stage}_assembly_stage_stats_raw.tsv")
out = Path("stage_qc/${meta.id}_${stage}_assembly_stage_stats_mqc.tsv")
text = raw.read_text().strip().splitlines()
with out.open('w') as f:
    print('# id: hifiasm_assembly_stage_stats', file=f)
    print('# section_name: Hifiasm assembly stage stats', file=f)
    print('# description: Per-stage assembly contiguity, GC, N-content, and contig size-bin metrics.', file=f)
    print('# plot_type: table', file=f)
    for line in text:
        print(line, file=f)
PY
  """
}


process FINAL_READ_MAPPING_QC_HIFIASM {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}/06_assembly_qc/hifiasm_read_mapping" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(asm), path(ont_reads)

  output:
    tuple val(meta), path("mapping_qc"), emit: mapping_qc

  script:
  def readsForPython = ont_reads.collect { it.toString() }.join(' ')
  """
  set -euo pipefail
  module load minimap2/2.26 || true
  module load python/anaconda/3.11.7 || true
  mkdir -p mapping_qc
  cp ${asm} mapping_qc/${meta.id}.hifiasm_ont_primary.fasta

  minimap2 -x map-ont --secondary=no -t ${task.cpus} mapping_qc/${meta.id}.hifiasm_ont_primary.fasta ${ont_reads.join(' ')} > mapping_qc/${meta.id}.reads_vs_final.primary.paf

  python3 - <<'PY' > mapping_qc/${meta.id}_final_read_mapping_stats_raw.tsv
import gzip
from pathlib import Path
sample = "${meta.id}_hifiasm_ont_primary"
reads = "${readsForPython}".split()
paf = Path("mapping_qc/${meta.id}.reads_vs_final.primary.paf")
fasta = Path("mapping_qc/${meta.id}.hifiasm_ont_primary.fasta")

def opengz(path):
    return gzip.open(path, 'rt') if str(path).endswith('.gz') else open(path)

total_reads=0
total_bases=0
for fq in reads:
    with opengz(fq) as h:
        for i,line in enumerate(h):
            if i % 4 == 1:
                total_reads += 1
                total_bases += len(line.strip())

assembly_bp=0
with fasta.open() as h:
    for line in h:
        if not line.startswith('>'):
            assembly_bp += len(line.strip())

mapped_reads=set()
aligned_bases=0
mapq_values=[]
with paf.open() as h:
    for line in h:
        if not line.strip():
            continue
        fields=line.strip().split('\t')
        if len(fields) < 12:
            continue
        qname=fields[0]
        qstart=int(fields[2]); qend=int(fields[3])
        mapq=int(fields[11])
        mapped_reads.add(qname)
        aligned_bases += max(0, qend-qstart)
        mapq_values.append(mapq)

mapped_n=len(mapped_reads)
mapping_rate = mapped_n / total_reads * 100 if total_reads else 0
aligned_vs_input = aligned_bases / total_bases * 100 if total_bases else 0
aligned_vs_assembly = aligned_bases / assembly_bp if assembly_bp else 0
mean_mapq = sum(mapq_values) / len(mapq_values) if mapq_values else 0
print('sample\ttotal_reads\ttotal_read_bases\tmapped_reads\tmapping_rate_percent\taligned_query_bases_primary\taligned_query_bases_percent_of_input\taligned_query_bases_per_assembly_bp\tmean_mapq_primary')
print(f'{sample}\t{total_reads}\t{total_bases}\t{mapped_n}\t{mapping_rate:.4f}\t{aligned_bases}\t{aligned_vs_input:.4f}\t{aligned_vs_assembly:.4f}\t{mean_mapq:.4f}')
PY

  python3 - <<'PY'
from pathlib import Path
raw = Path("mapping_qc/${meta.id}_final_read_mapping_stats_raw.tsv")
out = Path("mapping_qc/${meta.id}_final_read_mapping_stats_mqc.tsv")
text = raw.read_text().strip().splitlines()
with out.open('w') as f:
    print('# id: hifiasm_read_mapping_stats', file=f)
    print('# section_name: Hifiasm read-to-assembly mapping stats', file=f)
    print('# description: ONT reads mapped back to the hifiasm ONT primary assembly with minimap2 --secondary=no; useful for mapping rate and rough effective coverage.', file=f)
    print('# plot_type: table', file=f)
    for line in text:
        print(line, file=f)
PY
  """
}


process EDTA_REPEAT {
  tag { meta.id }
  label 'repeat'
  publishDir { "${params.outdir}/${meta.id}/07_edta" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(asm)

  output:
    tuple val(meta), path('edta_out'), path('edta_manifest.tsv'), emit: edta_dir

shell:
'''
set -euo pipefail

# ---------------- SMOKE MODE ----------------
if [[ "!{params.smoke}" == "true" ]]; then
  echo "[SMOKE] Skipping EDTA; simulating work for parallelism test"
  mkdir -p edta_out
  sleep !{params.smoke_sleep}
  echo "smoke_ok" > edta_out/SMOKE_OK.txt
  echo "$(hostname) $(date -Is)" > edta_out/SMOKE_HOST.txt
  {
    echo -e "genome_id\t!{meta.id}"
    echo -e "genome_fa\t!{asm}"
    echo -e "date\t$(date -Is)"
    echo -e "mode\tsmoke"
    echo -e "threads\t!{task.cpus}"
  } > edta_manifest.tsv
  exit 0
fi

# ---------------- REAL EDTA MODE ----------------
SING_BIN="/tools/singularity-3.8.4/bin/singularity"
RUN_OPTS="--no-home --cleanenv -B /home -B /scratch -B /mmfs1 -B /tools -B /cm/shared/apps"
IMG="!{params.edta_img}"

mkdir -p "$PWD/.nxf_tmp"
export SINGULARITYENV_TMPDIR="$PWD/.nxf_tmp"
export SINGULARITYENV_TMP="$PWD/.nxf_tmp"
export SINGULARITYENV_TEMP="$PWD/.nxf_tmp"
export SINGULARITYENV_TEMPDIR="$PWD/.nxf_tmp"
export SINGULARITYENV_HOME="$PWD"

"$SING_BIN" exec $RUN_OPTS "$IMG" /bin/bash <<'EOF'
set -euo pipefail
mkdir -p edta_out

echo "[EDTA] genome_id=!{meta.id}"
echo "[EDTA] genome_fa=!{asm}"
echo "[EDTA] threads=!{task.cpus}"
echo "[EDTA] phase=!{params.edta_phase} sensitive=!{params.edta_sensitive} overwrite=!{params.edta_overwrite}"
echo "[EDTA] pwd=$(pwd)"
echo "[EDTA] TMPDIR=${TMPDIR:-NA}"

if [[ "!{params.edta_phase}" == "A" ]]; then
  echo "[EDTA] Running PHASE A (library only): step=all anno=0"
  EDTA.pl \
    --genome "!{asm}" \
    --species others \
    --step all \
    --anno 0 \
    --sensitive !{params.edta_sensitive} \
    --threads !{task.cpus} \
    --overwrite !{params.edta_overwrite}

elif [[ "!{params.edta_phase}" == "B" ]]; then
  echo "[EDTA] Running PHASE B (annotation only): step=anno anno=1"
  EDTA.pl \
    --genome "!{asm}" \
    --species others \
    --step anno \
    --anno 1 \
    --threads !{task.cpus} \
    --overwrite 0

else
  echo "[EDTA] Running FULL (library + anno): step=all anno=1"
  EDTA.pl \
    --genome "!{asm}" \
    --species others \
    --step all \
    --anno 1 \
    --sensitive !{params.edta_sensitive} \
    --threads !{task.cpus} \
    --overwrite !{params.edta_overwrite}
fi

shopt -s dotglob nullglob
for item in *; do
  [[ "$item" == "edta_out" ]] && continue
  [[ "$item" == ".nxf_tmp" ]] && continue
  [[ "$item" == .command* ]] && continue
  mv "$item" edta_out/ 2>/dev/null || true
done

{
  echo -e "genome_id\t!{meta.id}"
  echo -e "genome_fa\t!{asm}"
  echo -e "date\t$(date -Is)"
  echo -e "edta_img\t!{params.edta_img}"
  echo -e "edta_phase\t!{params.edta_phase}"
  echo -e "edta_sensitive\t!{params.edta_sensitive}"
  echo -e "edta_overwrite\t!{params.edta_overwrite}"
  echo -e "threads\t!{task.cpus}"
} > edta_manifest.tsv
EOF
  '''
}

process REPEATMASKER_CUSTOM {
  tag { meta.id }
  label 'repeat'
  publishDir { "${params.outdir}/${meta.id}/08_repeatmasker" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(asm), path(edta_dir)

  output:
    tuple val(meta), path("repeatmasker"), emit: masked_out

  script:
  """
  set -euo pipefail
  module load repeatmasker/4.1.1

  echo "=== DEBUG REPEATMASKER_CUSTOM ==="
  echo "PWD=\$PWD"
  echo "HOST=\$(hostname)"
  echo "asm=${asm}"
  echo "edta_dir=${edta_dir}"
  echo
  echo "Top-level files:"
  ls -lah
  echo
  echo "edta_dir listing:"
  ls -lah ${edta_dir} || true
  echo
  echo "All staged EDTA files:"
  find -L ${edta_dir} -type f -maxdepth 5 -printf '%p\\t%s bytes\\n' | sort || true
  echo
  echo "Candidate Libraries:"
  find -L ${edta_dir} -type f \\( -name '*.mod.EDTA.TElib.fa' -o -name '*.EDTA.TElib.fa' -o -name '*.TElib.fa' \\) | sort || true
  echo "=== END DEBUG ==="

  mkdir -p repeatmasker
  cp ${asm} repeatmasker/${meta.id}.fa

  LIB=\$(find -L ${edta_dir} -type f \\( -name '*.mod.EDTA.TElib.fa' -o -name '*.EDTA.TElib.fa' -o -name '*.TElib.fa' \\) | sort | head -n 1)
  if [ -z "\${LIB}" ]; then
    echo "Could not find EDTA TE library in ${edta_dir}" >&2
    exit 1
  fi

  RepeatMasker -pa ${task.cpus} -lib "\${LIB}" -xsmall -gff repeatmasker/${meta.id}.fa

  masked=\$(find repeatmasker -maxdepth 1 -type f \\( -name '*.masked' -o -name '*.fa.masked' \\) | head -n 1)
  if [ -n "\${masked}" ]; then
    cp "\${masked}" repeatmasker/${meta.id}.softmasked.fa
  fi
  """
}

// ---- Annotation evidence preparation and optional gene prediction branch ----

process ISOSEQ_MAP_TRANSCRIPTS {
  tag { "${gmeta.id}:${ameta.sample_id}" }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/01_isoseq_map/${ameta.sample_id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), val(ameta), path(genome_fa), path(transcripts_fa)

  output:
    tuple val(gmeta), val(ameta), path("map/${ameta.sample_id}.isoforms.mm2.bam"), path("map/${ameta.sample_id}.isoforms.mm2.bam.bai"), emit: mapped_bam

  script:
  """
  set -euo pipefail
  module load minimap2/2.26 || true
  module load samtools/1.19 || true
  mkdir -p map

  minimap2 -t ${task.cpus} -ax splice:hq -uf --secondary=no ${genome_fa} ${transcripts_fa} | \
    samtools sort -@ ${task.cpus} -o map/${ameta.sample_id}.isoforms.mm2.bam
  samtools index map/${ameta.sample_id}.isoforms.mm2.bam
  test -s map/${ameta.sample_id}.isoforms.mm2.bam
  test -s map/${ameta.sample_id}.isoforms.mm2.bam.bai
  """
}

process ISOSEQ_STRINGTIE_SAMPLE {
  tag { "${gmeta.id}:${ameta.sample_id}" }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/02_isoseq_stringtie_sample/${ameta.sample_id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), val(ameta), path(mapped_bam), path(mapped_bai)

  output:
    tuple val(gmeta), val(ameta), path("stringtie/${ameta.sample_id}.isoseq.stringtie.gtf"), emit: sample_gtf

  script:
  """
  set -euo pipefail
  module load stringtie/2.1.6 || true
  mkdir -p stringtie

  ${params.stringtie_bin} ${mapped_bam} -L -p ${task.cpus} -o stringtie/${ameta.sample_id}.isoseq.stringtie.gtf
  test -s stringtie/${ameta.sample_id}.isoseq.stringtie.gtf
  """
}

process ISOSEQ_MERGE_STRINGTIE {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/03_isoseq_stringtie_merge" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), path(gtfs), path(genome_fa)

  output:
    tuple val(gmeta), path("merge/${gmeta.id}.isoseq_merged.stringtie.gtf"), path("merge/${gmeta.id}.isoseq_merged.transcripts.fa"), emit: merged_gtf

  script:
  """
  set -euo pipefail
  module load stringtie/2.1.6 || true
  module load gffreader/12.7 || true
  mkdir -p merge

  for f in ${gtfs.join(' ')}; do echo \$f; done > merge/gtf_list.txt
  ${params.stringtie_bin} --merge -p ${task.cpus} -o merge/${gmeta.id}.isoseq_merged.stringtie.gtf merge/gtf_list.txt
  test -s merge/${gmeta.id}.isoseq_merged.stringtie.gtf

  if command -v ${params.gffread_bin} >/dev/null 2>&1; then
    ${params.gffread_bin} merge/${gmeta.id}.isoseq_merged.stringtie.gtf -g ${genome_fa} -F -w merge/${gmeta.id}.isoseq_merged.transcripts.fa
  else
    touch merge/${gmeta.id}.isoseq_merged.transcripts.fa
  fi
  """
}

process RNASEQ_QC {
  tag { "${gmeta.id}:${ameta.sample_id}" }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/10_rnaseq_qc/${ameta.sample_id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), val(ameta), path(r1_reads), path(r2_reads)

  output:
    tuple val(gmeta), val(ameta), path("rnaseq_qc"), emit: qc_dir

  script:
  def r2cmd = r2_reads ? r2_reads.join(' ') : ''
  """
  set -euo pipefail
  mkdir -p rnaseq_qc

  printf "%s\n" ${r1_reads.join(' ')} > rnaseq_qc/R1_files.txt
  printf "%s\n" ${r2cmd} > rnaseq_qc/R2_files.txt
  {
    echo -e "genome_id\t${gmeta.id}"
    echo -e "sample_id\t${ameta.sample_id}"
    echo -e "tissue\t${ameta.tissue}"
    echo -e "developmental_stage\t${ameta.developmental_stage}"
    echo -e "sex\t${ameta.sex}"
    echo -e "read_layout\t${ameta.read_layout}"
    echo -e "strandedness\t${ameta.strandedness}"
    echo -e "platform\t${ameta.platform}"
  } > rnaseq_qc/sample_metadata.tsv

  if command -v fastqc >/dev/null 2>&1; then
    fastqc -t ${task.cpus} -o rnaseq_qc ${r1_reads.join(' ')} ${r2cmd} || true
  fi
  """
}

process STAR_INDEX {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/11_star_index" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), path(genome_fa)

  output:
    tuple val(gmeta), path("star_index"), emit: star_index

  script:
  """
  set -euo pipefail
  module load star/2.7.5 || module load STAR/2.7.5 || true
  mkdir -p star_index

  ${params.star_bin} \
    --runThreadN ${task.cpus} \
    --runMode genomeGenerate \
    --genomeDir star_index \
    --genomeFastaFiles ${genome_fa}

  test -s star_index/Genome
  """
}

process STAR_ALIGN_RNASEQ {
  tag { "${gmeta.id}:${ameta.sample_id}" }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/12_star_align/${ameta.sample_id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), val(ameta), path(star_index), path(r1_reads), path(r2_reads)

  output:
    tuple val(gmeta), val(ameta), path("star/${ameta.sample_id}.Aligned.sortedByCoord.out.bam"), path("star/${ameta.sample_id}.Aligned.sortedByCoord.out.bam.bai"), path("star/${ameta.sample_id}.Log.final.out"), emit: aligned_bam

  script:
  def r1 = r1_reads.join(',')
  def r2 = r2_reads ? r2_reads.join(',') : ''
  def readsIn = r2 ? "${r1} ${r2}" : "${r1}"
  """
  set -euo pipefail
  module load star/2.7.5 || module load STAR/2.7.5 || true
  module load samtools/1.19 || true
  mkdir -p star

  ${params.star_bin} \
    --runThreadN ${task.cpus} \
    --genomeDir ${star_index} \
    --readFilesIn ${readsIn} \
    --readFilesCommand zcat \
    --outSAMtype BAM SortedByCoordinate \
    --outSAMstrandField intronMotif \
    --outFileNamePrefix star/${ameta.sample_id}.

  samtools index -@ ${task.cpus} star/${ameta.sample_id}.Aligned.sortedByCoord.out.bam
  test -s star/${ameta.sample_id}.Aligned.sortedByCoord.out.bam
  test -s star/${ameta.sample_id}.Aligned.sortedByCoord.out.bam.bai
  """
}

process RNASEQ_STRINGTIE_SAMPLE {
  tag { "${gmeta.id}:${ameta.sample_id}" }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/13_rnaseq_stringtie_sample/${ameta.sample_id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), val(ameta), path(rna_bam), path(rna_bai), path(star_log)

  output:
    tuple val(gmeta), val(ameta), path("stringtie/${ameta.sample_id}.rnaseq.stringtie.gtf"), emit: sample_gtf

  script:
  def st = ameta.strandedness
  def strandOpt = (st in ['rf','reverse','fr-firststrand','firststrand']) ? '--rf' : ((st in ['fr','forward','fr-secondstrand','secondstrand']) ? '--fr' : '')
  """
  set -euo pipefail
  module load stringtie/2.1.6 || true
  mkdir -p stringtie

  ${params.stringtie_bin} ${rna_bam} ${strandOpt} -p ${task.cpus} -o stringtie/${ameta.sample_id}.rnaseq.stringtie.gtf
  test -s stringtie/${ameta.sample_id}.rnaseq.stringtie.gtf
  """
}

process RNASEQ_MERGE_STRINGTIE {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/14_rnaseq_stringtie_merge" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), path(gtfs), path(genome_fa)

  output:
    tuple val(gmeta), path("merge/${gmeta.id}.rnaseq_merged.stringtie.gtf"), path("merge/${gmeta.id}.rnaseq_merged.transcripts.fa"), emit: merged_gtf

  script:
  """
  set -euo pipefail
  module load stringtie/2.1.6 || true
  module load gffreader/12.7 || true
  mkdir -p merge

  for f in ${gtfs.join(' ')}; do echo \$f; done > merge/gtf_list.txt
  ${params.stringtie_bin} --merge -p ${task.cpus} -o merge/${gmeta.id}.rnaseq_merged.stringtie.gtf merge/gtf_list.txt
  test -s merge/${gmeta.id}.rnaseq_merged.stringtie.gtf

  if command -v ${params.gffread_bin} >/dev/null 2>&1; then
    ${params.gffread_bin} merge/${gmeta.id}.rnaseq_merged.stringtie.gtf -g ${genome_fa} -F -w merge/${gmeta.id}.rnaseq_merged.transcripts.fa
  else
    touch merge/${gmeta.id}.rnaseq_merged.transcripts.fa
  fi
  """
}

process MINIPROT_ALIGN_PROTEINS {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/20_miniprot" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), path(genome_fa), path(proteins_faa)

  output:
    tuple val(gmeta), path("miniprot/${gmeta.id}.protein_alignments.gff"), path("miniprot/${gmeta.id}.protein_alignments.paf"), emit: protein_gff

  script:
  """
  set -euo pipefail
  mkdir -p miniprot
  cat ${proteins_faa.join(' ')} > miniprot/protein_evidence.faa
  test -s miniprot/protein_evidence.faa

  ${params.miniprot_bin} -t ${task.cpus} --gff ${genome_fa} miniprot/protein_evidence.faa > miniprot/${gmeta.id}.protein_alignments.gff
  ${params.miniprot_bin} -t ${task.cpus} ${genome_fa} miniprot/protein_evidence.faa > miniprot/${gmeta.id}.protein_alignments.paf

  test -s miniprot/${gmeta.id}.protein_alignments.gff
  """
}

process BRAKER3_RUN {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/30_braker3" }, mode: 'symlink', overwrite: true

  input:
    tuple val(gmeta), path(genome_fa), path(rna_bams)

  output:
    tuple val(gmeta), path("braker3"), emit: braker_dir

  script:
  def protOpt = params.protein_db_faa ? "--prot_seq=${params.protein_db_faa}" : ""
  def speciesName = gmeta.id.replaceAll('[^A-Za-z0-9_]', '_')
  def brakerCmd = params.braker_use_container ? "singularity exec --cleanenv -B /home -B /scratch -B /mmfs1 -B /tmp ${params.braker_img} braker.pl" : "braker.pl"
  """
  set -euo pipefail

  if [ "${params.braker_use_container}" = "true" ]; then
    module load singularity/3.8.4 || true
    if [ -z "${params.braker_img}" ]; then
      echo "params.braker_use_container=true but params.braker_img is empty." >&2
      exit 1
    fi
  else
    module load braker3/0 augustus/3.3 genemark/4.72 || true
  fi

  mkdir -p braker3 bam_inputs

  # BRAKER/AUGUSTUS needs a writable config directory for new species params.
  # Easley leaves AUGUSTUS_CONFIG_PATH unset under braker3/0, so copy the system config.
  if [ -d "${params.augustus_config_src}" ]; then
    cp -r "${params.augustus_config_src}" augustus_config
    chmod -R u+w augustus_config
    export AUGUSTUS_CONFIG_PATH="\$PWD/augustus_config"
    export SINGULARITYENV_AUGUSTUS_CONFIG_PATH="\$AUGUSTUS_CONFIG_PATH"
  fi

  for b in ${rna_bams.join(' ')}; do
    cp \$b bam_inputs/
  done
  BAM_LIST=\$(find bam_inputs -maxdepth 1 -name '*.bam' | sort | paste -sd, -)
  test -n "\$BAM_LIST"

  echo "BRAKER command: ${brakerCmd}"
  echo "AUGUSTUS_CONFIG_PATH=\${AUGUSTUS_CONFIG_PATH:-unset}"
  which braker.pl || true
  which augustus || true
  which gmes_petap.pl || true

  echo "Cleanup of previous failed runs."
  rm -rf "\${AUGUSTUS_CONFIG_PATH}/species/${speciesName}"

  ${brakerCmd} \
    --genome=${genome_fa} \
    --species=${speciesName} \
    --bam=\$BAM_LIST \
    ${protOpt} \
    --threads=${task.cpus} \
    --workingdir=braker3 \
    --gff3

  find braker3 -type f | sort > braker3/braker3_file_manifest.txt
  """
}


process FUNCTIONAL_MANIFEST_AUDIT {
  tag "functional_manifest"
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/00_manifest_audit" }, mode: params.publishMode, overwrite: true

  input:
    path functional_manifest

  output:
    path("functional_manifest_audit.tsv"), emit: audit_tsv
    path("functional_manifest_missing_paths.tsv"), emit: missing_paths_tsv

  script:
  """
  set -euo pipefail

  PYTHON="${params.functional_python}"
  FAIL_ON_MISSING="${params.functional_fail_on_missing}"

  if [[ ! -x "\$PYTHON" ]]; then
    echo "ERROR: functional_python is not executable: \$PYTHON" >&2
    exit 1
  fi

  "\$PYTHON" - "${functional_manifest}" "\$FAIL_ON_MISSING" <<'PY'
import csv
import sys
from pathlib import Path

manifest = Path(sys.argv[1])
fail_on_missing = sys.argv[2].strip().lower() in {"1", "true", "t", "yes", "y"}

required_columns = [
    "species",
    "assembly_name",
    "genome_fasta",
    "gff3",
    "gtf",
    "protein_fasta",
    "cds_fasta",
    "functional_annotation_tsv",
    "dsxA",
    "dsxB",
    "dsx_genomic_region",
    "dsx_protein_fasta",
    "dsx_cds_fasta",
    "manuscript_doi",
    "source_url",
    "resource_role",
    "notes",
]

path_columns = [
    "genome_fasta",
    "gff3",
    "gtf",
    "protein_fasta",
    "cds_fasta",
    "functional_annotation_tsv",
    "dsxA",
    "dsxB",
    "dsx_genomic_region",
    "dsx_protein_fasta",
    "dsx_cds_fasta",
]

missing_rows = []
audit_rows = []

def clean(value):
    return (value or "").strip()

def usable(value):
    value = clean(value)
    return bool(value) and value.lower() not in {"na", "nan", "none", "null"} and value != "."

with manifest.open(newline="") as handle:
    reader = csv.DictReader(handle, delimiter=chr(9))
    fieldnames = reader.fieldnames or []

    missing_columns = [col for col in required_columns if col not in fieldnames]
    if missing_columns:
        raise SystemExit("ERROR: manifest missing required columns: " + ",".join(missing_columns))

    for row_index, row in enumerate(reader, start=2):
        species = clean(row.get("species"))
        assembly_name = clean(row.get("assembly_name"))
        resource_role = clean(row.get("resource_role"))

        if not species:
            raise SystemExit("ERROR: row {} missing species".format(row_index))

        path_status = {}
        for col in path_columns:
            value = clean(row.get(col))
            if not usable(value):
                path_status[col] = "NA"
                continue
            if value.startswith(("http://", "https://")):
                path_status[col] = "URL"
                continue
            if Path(value).exists():
                path_status[col] = "present"
            else:
                path_status[col] = "missing"
                missing_rows.append({
                    "row_index": row_index,
                    "species": species,
                    "assembly_name": assembly_name,
                    "column": col,
                    "path": value,
                })

        audit_rows.append({
            "row_index": row_index,
            "species": species,
            "assembly_name": assembly_name,
            "resource_role": resource_role,
            "has_genome_fasta": path_status["genome_fasta"],
            "has_gff3": path_status["gff3"],
            "has_gtf": path_status["gtf"],
            "has_protein_fasta": path_status["protein_fasta"],
            "has_cds_fasta": path_status["cds_fasta"],
            "has_functional_annotation_tsv": path_status["functional_annotation_tsv"],
            "has_dsx_genomic_region": path_status["dsx_genomic_region"],
            "has_dsx_protein_fasta": path_status["dsx_protein_fasta"],
            "has_dsx_cds_fasta": path_status["dsx_cds_fasta"],
            "phase1_fasta_stats_ready": (
                path_status["protein_fasta"] == "present" and
                path_status["cds_fasta"] == "present"
            ),
        })

with open("functional_manifest_audit.tsv", "w", newline="") as handle:
    fieldnames = [
        "row_index",
        "species",
        "assembly_name",
        "resource_role",
        "has_genome_fasta",
        "has_gff3",
        "has_gtf",
        "has_protein_fasta",
        "has_cds_fasta",
        "has_functional_annotation_tsv",
        "has_dsx_genomic_region",
        "has_dsx_protein_fasta",
        "has_dsx_cds_fasta",
        "phase1_fasta_stats_ready",
    ]
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    writer.writerows(audit_rows)

with open("functional_manifest_missing_paths.tsv", "w", newline="") as handle:
    fieldnames = ["row_index", "species", "assembly_name", "column", "path"]
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    writer.writerows(missing_rows)

print("Functional manifest rows: {}".format(len(audit_rows)))
print("Missing local paths: {}".format(len(missing_rows)))

if missing_rows and fail_on_missing:
    raise SystemExit("ERROR: missing local manifest paths detected")
PY
  """
}

process FUNCTIONAL_FASTA_STATS {
  tag { "${meta.species}:${meta.assembly_name}" }
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/01_fasta_stats/${meta.species}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(protein_fasta), path(cds_fasta)

  output:
    tuple val(meta), path("*.functional_fasta_stats.tsv"), path("*.protein.ids.txt"), path("*.cds.ids.txt"), emit: stats

  script:
  def safeSpecies = meta.species.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  def safeAssembly = meta.assembly_name.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  """
  set -euo pipefail

  module load seqkit/2.5.0 || true

  SEQKIT="${params.functional_seqkit_bin}"
  if [[ -z "\$SEQKIT" ]]; then
    SEQKIT="seqkit"
  fi

  if [[ -x "\$SEQKIT" ]]; then
    SEQKIT_CMD="\$SEQKIT"
  else
    SEQKIT_CMD="\$(command -v "\$SEQKIT" || true)"
  fi

  if [[ -z "\$SEQKIT_CMD" || ! -x "\$SEQKIT_CMD" ]]; then
    echo "ERROR: seqkit unavailable. Set params.functional_seqkit_bin or load seqkit/2.5.0." >&2
    exit 1
  fi

  PREFIX="${safeSpecies}.${safeAssembly}"

  "\$SEQKIT_CMD" stats -T "${protein_fasta}" "${cds_fasta}" > "\${PREFIX}.seqkit_stats.raw.tsv"
  "\$SEQKIT_CMD" seq -n "${protein_fasta}" > "\${PREFIX}.protein.ids.txt"
  "\$SEQKIT_CMD" seq -n "${cds_fasta}" > "\${PREFIX}.cds.ids.txt"

  "${params.functional_python}" - \
    "\${PREFIX}.seqkit_stats.raw.tsv" \
    "\${PREFIX}.functional_fasta_stats.tsv" \
    "${meta.species}" \
    "${meta.assembly_name}" \
    "${meta.resource_role}" <<'PY'
import csv
import sys
from pathlib import Path

raw_path = Path(sys.argv[1])
out_path = Path(sys.argv[2])
species = sys.argv[3]
assembly_name = sys.argv[4]
resource_role = sys.argv[5]

molecules = ["protein", "cds"]
rows = []

with raw_path.open(newline="") as handle:
    reader = csv.DictReader(handle, delimiter=chr(9))
    for idx, row in enumerate(reader):
        molecule = molecules[idx] if idx < len(molecules) else "unknown"
        rows.append({
            "species": species,
            "assembly_name": assembly_name,
            "resource_role": resource_role,
            "molecule": molecule,
            "file": row.get("file", ""),
            "format": row.get("format", ""),
            "type": row.get("type", ""),
            "num_seqs": row.get("num_seqs", ""),
            "sum_len": row.get("sum_len", ""),
            "min_len": row.get("min_len", ""),
            "avg_len": row.get("avg_len", ""),
            "max_len": row.get("max_len", ""),
        })

if len(rows) != 2:
    raise SystemExit("ERROR: expected seqkit stats for protein and CDS FASTAs")

for row in rows:
    try:
        n = int(str(row["num_seqs"]).replace(",", ""))
    except Exception:
        raise SystemExit("ERROR: could not parse num_seqs for {}".format(row["molecule"]))
    if n < 1:
        raise SystemExit("ERROR: no sequences detected for {}".format(row["molecule"]))

with out_path.open("w", newline="") as handle:
    fieldnames = [
        "species",
        "assembly_name",
        "resource_role",
        "molecule",
        "file",
        "format",
        "type",
        "num_seqs",
        "sum_len",
        "min_len",
        "avg_len",
        "max_len",
    ]
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    writer.writerows(rows)
PY
  """
}

process FUNCTIONAL_PHASE1_SUMMARY {
  tag "functional_phase1_summary"
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/90_phase1_summary" }, mode: params.publishMode, overwrite: true

  input:
    path manifest_audit
    path missing_paths
    path stats_files

  output:
    path("functional_phase1_summary.tsv"), emit: summary_tsv
    path("functional_phase1_STATUS.txt"), emit: status_txt

  script:
  def statsArgs = stats_files.collect { it.toString() }.join(' ')
  """
  set -euo pipefail

  "${params.functional_python}" - \
    "${manifest_audit}" \
    "${missing_paths}" \
    functional_phase1_summary.tsv \
    ${statsArgs} <<'PY'
import csv
import sys
from pathlib import Path

manifest_audit = Path(sys.argv[1])
missing_paths = Path(sys.argv[2])
out_path = Path(sys.argv[3])
stats_paths = [Path(p) for p in sys.argv[4:]]

with manifest_audit.open(newline="") as handle:
    audit_rows = list(csv.DictReader(handle, delimiter=chr(9)))

with missing_paths.open(newline="") as handle:
    missing_rows = list(csv.DictReader(handle, delimiter=chr(9)))

stats_rows = []
for path in stats_paths:
    with path.open(newline="") as handle:
        stats_rows.extend(list(csv.DictReader(handle, delimiter=chr(9))))

species_total = len(audit_rows)
fasta_ready = sum(1 for row in audit_rows if row.get("phase1_fasta_stats_ready") == "True")
stats_species = sorted({row["species"] for row in stats_rows})
protein_rows = [row for row in stats_rows if row.get("molecule") == "protein"]
cds_rows = [row for row in stats_rows if row.get("molecule") == "cds"]

def sum_num(rows):
    total = 0
    for row in rows:
        total += int(str(row.get("num_seqs", "0")).replace(",", ""))
    return total

summary = [
    ("manifest_species_rows", species_total),
    ("manifest_rows_ready_for_fasta_stats", fasta_ready),
    ("species_with_fasta_stats", len(stats_species)),
    ("total_protein_fastas_summarized", len(protein_rows)),
    ("total_cds_fastas_summarized", len(cds_rows)),
    ("total_protein_sequences", sum_num(protein_rows)),
    ("total_cds_sequences", sum_num(cds_rows)),
    ("missing_local_paths", len(missing_rows)),
    ("overall_status", "PASS" if not missing_rows and len(stats_species) == fasta_ready else "FAIL"),
]

with out_path.open("w", newline="") as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(["metric", "value"])
    writer.writerows(summary)
PY

  STATUS="\$(awk -F'\t' '\$1=="overall_status" {print \$2}' functional_phase1_summary.tsv)"

  cat > functional_phase1_STATUS.txt <<EOF
STATUS=\$STATUS
STAGE=functional_annotation_phase1
SUMMARY=Functional annotation manifest was parsed, local non-NA paths were checked, and protein/CDS FASTA statistics were generated for all manifest rows with both protein_fasta and cds_fasta.
EOF

  if [[ "\$STATUS" != "PASS" ]]; then
    echo "ERROR: functional annotation phase 1 failed summary validation" >&2
    cat functional_phase1_summary.tsv >&2
    exit 1
  fi
  """
}


process FUNCTIONAL_EGGNOG_ANNOTATE {
  tag { "${meta.species}:${meta.assembly_name}" }
  label 'functional_eggnog'
  publishDir { "${params.outdir}/80_functional_annotation/02_eggnog/${meta.species}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(protein_fasta)

  output:
    tuple val(meta), path("*.emapper.annotations"), path("*.emapper.no_annotations"), path("*.eggnog_status.tsv"), emit: eggnog

  script:
  def safeSpecies = meta.species.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  def safeAssembly = meta.assembly_name.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  """
  set -euo pipefail

  PREFIX="${safeSpecies}.${safeAssembly}"
  INPUT_FASTA="\${PREFIX}.eggnog.input.faa"
  SUBSET_IDS="${params.functional_eggnog_subset_ids}"

  EGGNOG_ENV="${params.functional_eggnog_env}"
  EMAPPER="${params.functional_eggnog_bin}"
  DATA_DIR="${params.functional_eggnog_data_dir}"
  DMND_DB="${params.functional_eggnog_dmnd_db}"

  if [[ -n "\$EGGNOG_ENV" && -s "\$EGGNOG_ENV/bin/activate" ]]; then
    source "\$EGGNOG_ENV/bin/activate"
  fi

  if [[ -x "\$EMAPPER" ]]; then
    EMAPPER_CMD="\$EMAPPER"
  else
    EMAPPER_CMD="\$(command -v "\$EMAPPER" || true)"
  fi

  if [[ -z "\$EMAPPER_CMD" || ! -x "\$EMAPPER_CMD" ]]; then
    echo "ERROR: emapper.py unavailable. Set params.functional_eggnog_bin or params.functional_eggnog_env." >&2
    exit 1
  fi

  if [[ ! -s "\$DATA_DIR/eggnog.db" ]]; then
    echo "ERROR: EggNOG database not found: \$DATA_DIR/eggnog.db" >&2
    exit 1
  fi

  if [[ ! -s "\$DMND_DB" ]]; then
    echo "ERROR: EggNOG DIAMOND database not found: \$DMND_DB" >&2
    exit 1
  fi

  "${params.functional_python}" - \
    "${protein_fasta}" \
    "\$INPUT_FASTA" \
    "\$SUBSET_IDS" \
    "${meta.species}" \
    "${meta.assembly_name}" \
    "\${PREFIX}.eggnog_input_manifest.tsv" <<'PY'
import gzip
import sys
from pathlib import Path
import csv

source = Path(sys.argv[1])
out = Path(sys.argv[2])
subset_ids = [x.strip() for x in sys.argv[3].split(',') if x.strip()]
species = sys.argv[4]
assembly_name = sys.argv[5]
manifest_out = Path(sys.argv[6])

if not source.exists():
    raise SystemExit("ERROR: protein FASTA does not exist: {}".format(source))

def open_text(path):
    if str(path).endswith('.gz'):
        return gzip.open(path, 'rt')
    return path.open()

def fasta_records(path):
    header = None
    seq = []
    with open_text(path) as handle:
        for line in handle:
            line = line.rstrip(chr(10)).rstrip(chr(13))
            if not line:
                continue
            if line.startswith('>'):
                if header is not None:
                    yield header, ''.join(seq)
                header = line[1:]
                seq = []
            else:
                seq.append(line)
        if header is not None:
            yield header, ''.join(seq)

selected = []
all_count = 0
subset_set = set(subset_ids)

with out.open('w') as output:
    for header, seq in fasta_records(source):
        all_count += 1
        seq_id = header.split()[0]
        if subset_set and seq_id not in subset_set:
            continue
        selected.append(seq_id)
        output.write('>' + header + chr(10))
        for i in range(0, len(seq), 80):
            output.write(seq[i:i+80] + chr(10))

if subset_set:
    selected_set = set(selected)
    missing = [x for x in subset_ids if x not in selected_set]
    if missing:
        raise SystemExit("ERROR: requested EggNOG subset IDs missing from {}: {}".format(source, ','.join(missing)))

if not selected:
    raise SystemExit("ERROR: no protein sequences selected for EggNOG from {}".format(source))

with manifest_out.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['species', 'assembly_name', 'source_fasta', 'output_fasta', 'source_sequence_count', 'selected_sequence_count', 'subset_ids'])
    writer.writerow([species, assembly_name, str(source), str(out), all_count, len(selected), ','.join(subset_ids) if subset_ids else 'ALL'])
PY

  "\$EMAPPER_CMD" \
    --itype proteins \
    --data_dir "\$DATA_DIR" \
    --dmnd_db "\$DMND_DB" \
    --cpu ${task.cpus} \
    --override \
    --output_dir . \
    -i "\$INPUT_FASTA" \
    -o "\$PREFIX" \
    ${params.functional_eggnog_extra_args}

  touch "\${PREFIX}.emapper.annotations"
  touch "\${PREFIX}.emapper.no_annotations"
  touch "\${PREFIX}.emapper.hits"
  touch "\${PREFIX}.emapper.seed_orthologs"

  "${params.functional_python}" - \
    "\${PREFIX}.eggnog_input_manifest.tsv" \
    "\${PREFIX}.emapper.annotations" \
    "\${PREFIX}.emapper.no_annotations" \
    "\${PREFIX}.eggnog_status.tsv" \
    "${meta.species}" \
    "${meta.assembly_name}" \
    "${meta.resource_role}" <<'PY'
import csv
import sys
from pathlib import Path

input_manifest = Path(sys.argv[1])
annotations = Path(sys.argv[2])
no_annotations = Path(sys.argv[3])
out_path = Path(sys.argv[4])
species = sys.argv[5]
assembly_name = sys.argv[6]
resource_role = sys.argv[7]

selected_sequence_count = 'NA'
with input_manifest.open(newline='') as handle:
    reader = csv.DictReader(handle, delimiter=chr(9))
    rows = list(reader)
    if rows:
        selected_sequence_count = rows[0].get('selected_sequence_count', 'NA')

def count_emapper_data_rows(path):
    if not path.exists():
        return 0
    n = 0
    with path.open(errors='replace') as handle:
        for line in handle:
            if not line.strip() or line.startswith('#'):
                continue
            n += 1
    return n

annotation_rows = count_emapper_data_rows(annotations)
no_annotation_rows = count_emapper_data_rows(no_annotations)

with out_path.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['species', 'assembly_name', 'resource_role', 'selected_sequence_count', 'annotation_rows', 'no_annotation_rows', 'annotations_file', 'no_annotations_file', 'overall_status'])
    writer.writerow([species, assembly_name, resource_role, selected_sequence_count, annotation_rows, no_annotation_rows, str(annotations), str(no_annotations), 'PASS'])
PY
  """
}

process FUNCTIONAL_EGGNOG_SUMMARY {
  tag "functional_eggnog_summary"
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/90_phase2_eggnog_summary" }, mode: params.publishMode, overwrite: true

  input:
    path status_files
    path annotation_files

  output:
    path("functional_eggnog_summary.tsv"), emit: summary_tsv
    path("functional_eggnog_combined_annotations.tsv"), emit: combined_annotations_tsv

  script:
  def statusArgs = status_files.collect { it.toString() }.join(' ')
  def annotationArgs = annotation_files.collect { it.toString() }.join(' ')
  """
  set -euo pipefail

  "${params.functional_python}" - \
    functional_eggnog_summary.tsv \
    functional_eggnog_combined_annotations.tsv \
    --status ${statusArgs} \
    --annotations ${annotationArgs} <<'PY'
import csv
import sys
from pathlib import Path

out_summary = Path(sys.argv[1])
out_combined = Path(sys.argv[2])
args = sys.argv[3:]
status_paths = []
annotation_paths = []
mode = None
for arg in args:
    if arg == '--status':
        mode = 'status'
        continue
    if arg == '--annotations':
        mode = 'annotations'
        continue
    if mode == 'status':
        status_paths.append(Path(arg))
    elif mode == 'annotations':
        annotation_paths.append(Path(arg))

status_rows = []
for path in status_paths:
    with path.open(newline='') as handle:
        status_rows.extend(list(csv.DictReader(handle, delimiter=chr(9))))

annotation_total = 0
combined_header = None
combined_rows = []
for path in annotation_paths:
    header = None
    with path.open(errors='replace') as handle:
        for line in handle:
            line = line.rstrip(chr(10)).rstrip(chr(13))
            if not line:
                continue
            if line.startswith('#'):
                if line.startswith('#query'):
                    header = line.lstrip('#').split(chr(9))
                continue
            if header is None:
                continue
            values = line.split(chr(9))
            if len(values) < len(header):
                values += [''] * (len(header) - len(values))
            row = dict(zip(header, values))
            row['_source_file'] = str(path)
            combined_rows.append(row)
            annotation_total += 1
            if combined_header is None:
                combined_header = header + ['_source_file']

with out_combined.open('w', newline='') as handle:
    if combined_header is None:
        writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
        writer.writerow(['query', '_source_file'])
    else:
        writer = csv.DictWriter(handle, fieldnames=combined_header, delimiter=chr(9), lineterminator=chr(10), extrasaction='ignore')
        writer.writeheader()
        writer.writerows(combined_rows)

selected_total = 0
annotation_rows_total = 0
no_annotation_rows_total = 0
failed_runs = 0
species = set()
for row in status_rows:
    species.add(row.get('species', ''))
    try:
        selected_total += int(str(row.get('selected_sequence_count', '0')).replace(',', ''))
    except Exception:
        pass
    try:
        annotation_rows_total += int(str(row.get('annotation_rows', '0')).replace(',', ''))
    except Exception:
        pass
    try:
        no_annotation_rows_total += int(str(row.get('no_annotation_rows', '0')).replace(',', ''))
    except Exception:
        pass
    if row.get('overall_status') != 'PASS':
        failed_runs += 1

summary = [
    ('eggnog_runs', len(status_rows)),
    ('eggnog_species', len([x for x in species if x])),
    ('selected_sequences_total', selected_total),
    ('annotation_rows_total', annotation_rows_total),
    ('no_annotation_rows_total', no_annotation_rows_total),
    ('combined_annotation_rows', annotation_total),
    ('failed_runs', failed_runs),
    ('overall_status', 'PASS' if status_rows and failed_runs == 0 else 'FAIL'),
]

with out_summary.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['metric', 'value'])
    writer.writerows(summary)
PY
  """
}

process FUNCTIONAL_DSX_PROPAGATION_AUDIT {
  tag "functional_dsx_propagation_audit"
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/91_dsx_propagation_audit" }, mode: params.publishMode, overwrite: true

  input:
    path annotation_files
    path no_annotation_files

  output:
    path("functional_dsx_propagation_audit.tsv"), emit: audit_tsv

  script:
  def annotationArgs = annotation_files.collect { it.toString() }.join(' ')
  def noAnnotationArgs = no_annotation_files.collect { it.toString() }.join(' ')
  """
  set -euo pipefail

  "${params.functional_python}" - \
    "${params.functional_dsx_ids}" \
    functional_dsx_propagation_audit.tsv \
    --annotations ${annotationArgs} \
    --no-annotations ${noAnnotationArgs} <<'PY'
import csv
import sys
from pathlib import Path

ids = [x.strip() for x in sys.argv[1].split(',') if x.strip()]
out_path = Path(sys.argv[2])
args = sys.argv[3:]
annotation_paths = []
no_annotation_paths = []
mode = None
for arg in args:
    if arg == '--annotations':
        mode = 'annotations'
        continue
    if arg == '--no-annotations':
        mode = 'no_annotations'
        continue
    if mode == 'annotations':
        annotation_paths.append(Path(arg))
    elif mode == 'no_annotations':
        no_annotation_paths.append(Path(arg))

def source_label(path):
    name = path.name
    for suffix in ['.emapper.annotations', '.emapper.no_annotations']:
        if name.endswith(suffix):
            return name[:-len(suffix)]
    return path.stem

def read_query_set(paths):
    hits = {}
    for path in paths:
        label = source_label(path)
        if not path.exists():
            continue
        with path.open(errors='replace') as handle:
            for line in handle:
                if not line.strip() or line.startswith('#'):
                    continue
                query = line.split(chr(9), 1)[0].strip()
                if query:
                    hits.setdefault(query, set()).add(label)
    return hits

annotated = read_query_set(annotation_paths)
no_annotated = read_query_set(no_annotation_paths)

with out_path.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['target_id', 'propagation_status', 'annotation_sources', 'no_annotation_sources'])
    for target in ids:
        ann_sources = sorted(annotated.get(target, set()))
        no_sources = sorted(no_annotated.get(target, set()))
        if ann_sources:
            status = 'FOUND_ANNOTATION'
        elif no_sources:
            status = 'FOUND_NO_ANNOTATION'
        else:
            status = 'MISSING'
        writer.writerow([target, status, ','.join(ann_sources), ','.join(no_sources)])
PY
  """
}

process FUNCTIONAL_PHASE2_SUMMARY {
  tag "functional_phase2_summary"
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/92_phase2_summary" }, mode: params.publishMode, overwrite: true

  input:
    path eggnog_summary
    path dsx_audit

  output:
    path("functional_phase2_summary.tsv"), emit: summary_tsv
    path("functional_phase2_STATUS.txt"), emit: status_txt

  script:
  """
  set -euo pipefail

  "${params.functional_python}" - \
    "${eggnog_summary}" \
    "${dsx_audit}" \
    "${params.functional_require_dsx_propagation}" \
    functional_phase2_summary.tsv <<'PY'
import csv
import sys
from pathlib import Path

eggnog_summary = Path(sys.argv[1])
dsx_audit = Path(sys.argv[2])
require_dsx = sys.argv[3].lower() in {'1', 'true', 'yes', 'y'}
out_path = Path(sys.argv[4])

metrics = {}
with eggnog_summary.open(newline='') as handle:
    reader = csv.DictReader(handle, delimiter=chr(9))
    for row in reader:
        metrics[row['metric']] = row['value']

with dsx_audit.open(newline='') as handle:
    dsx_rows = list(csv.DictReader(handle, delimiter=chr(9)))

missing_dsx = [row['target_id'] for row in dsx_rows if row.get('propagation_status') == 'MISSING']
found_annotation = [row['target_id'] for row in dsx_rows if row.get('propagation_status') == 'FOUND_ANNOTATION']
found_no_annotation = [row['target_id'] for row in dsx_rows if row.get('propagation_status') == 'FOUND_NO_ANNOTATION']

eggnog_pass = metrics.get('overall_status') == 'PASS'
dsx_pass = (not require_dsx) or not missing_dsx
overall = 'PASS' if eggnog_pass and dsx_pass else 'FAIL'

summary = [
    ('eggnog_overall_status', metrics.get('overall_status', 'NA')),
    ('eggnog_runs', metrics.get('eggnog_runs', '0')),
    ('eggnog_species', metrics.get('eggnog_species', '0')),
    ('selected_sequences_total', metrics.get('selected_sequences_total', '0')),
    ('annotation_rows_total', metrics.get('annotation_rows_total', '0')),
    ('no_annotation_rows_total', metrics.get('no_annotation_rows_total', '0')),
    ('dsx_targets_checked', len(dsx_rows)),
    ('dsx_targets_found_annotation', len(found_annotation)),
    ('dsx_targets_found_no_annotation', len(found_no_annotation)),
    ('dsx_targets_missing', len(missing_dsx)),
    ('missing_dsx_ids', ','.join(missing_dsx) if missing_dsx else 'none'),
    ('overall_status', overall),
]

with out_path.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['metric', 'value'])
    writer.writerows(summary)
PY

  STATUS="\$(awk -F'\t' '\$1=="overall_status" {print \$2}' functional_phase2_summary.tsv)"

  cat > functional_phase2_STATUS.txt <<EOF
STATUS=\$STATUS
STAGE=functional_annotation_phase2_eggnog
SUMMARY=Functional annotation Phase 2 ran EggNOG-mapper for the selected manifest species and audited propagation of configured dsx target protein IDs through EggNOG outputs.
EOF

  if [[ "\$STATUS" != "PASS" ]]; then
    echo "ERROR: functional annotation phase 2 failed summary validation" >&2
    cat functional_phase2_summary.tsv >&2
    exit 1
  fi
  """
}

process FUNCTIONAL_PHASE3_REPORT {
  tag { "${meta.species}:${meta.assembly_name}" }
  label 'functional'
  publishDir { "${params.outdir}/80_functional_annotation/99_final_summary/${meta.species}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(protein_fasta), path(cds_fasta), path(gff3), path(gtf), path(dsx_gff3), path(dsx_protein_fasta), path(dsx_cds_fasta)
    path eggnog_combined_annotations
    path eggnog_summary
    path phase2_summary
    path dsx_audit
    path phase1_summary
    path functional_manifest

  output:
    tuple val(meta), path("*.eggnog.functional_annotation.cleaned.tsv"), path("*.protein_annotation_accounting.tsv"), path("*.curated_dsx_functional_summary.tsv"), path("*.functional_category_summary.tsv"), path("*.final_annotation_bundle_manifest.tsv"), path("*.FINDINGS.functional_annotation.txt"), path("*.functional_phase3_summary.tsv"), path("*.functional_phase3_STATUS.txt"), emit: final_reports

  script:
  def safeSpecies = meta.species.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  def safeAssembly = meta.assembly_name.replaceAll(/[^A-Za-z0-9_.-]+/, "_")
  """
  set -euo pipefail

  PREFIX="${safeSpecies}.${safeAssembly}"

  "${params.functional_python}" - \
    "${meta.species}" \
    "${meta.assembly_name}" \
    "${meta.resource_role}" \
    "${params.functional_dsx_ids}" \
    "\$PREFIX" \
    "${protein_fasta}" \
    "${cds_fasta}" \
    "${gff3}" \
    "${gtf}" \
    "${dsx_gff3}" \
    "${dsx_protein_fasta}" \
    "${dsx_cds_fasta}" \
    "${eggnog_combined_annotations}" \
    "${eggnog_summary}" \
    "${phase2_summary}" \
    "${dsx_audit}" \
    "${phase1_summary}" \
    "${functional_manifest}" \
    "${meta.protein_fasta}" \
    "${meta.cds_fasta}" \
    "${meta.gff3}" \
    "${meta.gtf}" \
    "${meta.dsx_genomic_region}" \
    "${meta.dsx_protein_fasta}" \
    "${meta.dsx_cds_fasta}" <<'PY'
import csv
import gzip
import hashlib
import sys
from collections import Counter
from pathlib import Path
from urllib.parse import unquote

species = sys.argv[1]
assembly_name = sys.argv[2]
resource_role = sys.argv[3]
dsx_ids = [x.strip() for x in sys.argv[4].split(',') if x.strip()]
prefix = sys.argv[5]

protein_fasta = Path(sys.argv[6])
cds_fasta = Path(sys.argv[7])
gff3 = Path(sys.argv[8])
gtf = Path(sys.argv[9])
dsx_gff3 = Path(sys.argv[10])
dsx_protein_fasta = Path(sys.argv[11])
dsx_cds_fasta = Path(sys.argv[12])
eggnog_combined = Path(sys.argv[13])
eggnog_summary = Path(sys.argv[14])
phase2_summary = Path(sys.argv[15])
dsx_audit = Path(sys.argv[16])
phase1_summary = Path(sys.argv[17])
functional_manifest = Path(sys.argv[18])

orig_protein_fasta = sys.argv[19]
orig_cds_fasta = sys.argv[20]
orig_gff3 = sys.argv[21]
orig_gtf = sys.argv[22]
orig_dsx_gff3 = sys.argv[23]
orig_dsx_protein_fasta = sys.argv[24]
orig_dsx_cds_fasta = sys.argv[25]

cleaned_out = Path(prefix + '.eggnog.functional_annotation.cleaned.tsv')
accounting_out = Path(prefix + '.protein_annotation_accounting.tsv')
dsx_out = Path(prefix + '.curated_dsx_functional_summary.tsv')
category_out = Path(prefix + '.functional_category_summary.tsv')
bundle_out = Path(prefix + '.final_annotation_bundle_manifest.tsv')
findings_out = Path(prefix + '.FINDINGS.functional_annotation.txt')
summary_out = Path(prefix + '.functional_phase3_summary.tsv')
status_out = Path(prefix + '.functional_phase3_STATUS.txt')

def clean(value):
    return (value or '').strip()

def meaningful(value):
    value = clean(value)
    return bool(value) and value not in {'-', 'NA', 'na', 'None', 'none', 'nan', '.'}

def open_text(path):
    if str(path).endswith('.gz'):
        return gzip.open(path, 'rt')
    return path.open(errors='replace')

def fasta_records(path):
    header = None
    seq = []
    with open_text(path) as handle:
        for line in handle:
            line = line.rstrip(chr(10)).rstrip(chr(13))
            if not line:
                continue
            if line.startswith('>'):
                if header is not None:
                    yield header, ''.join(seq)
                header = line[1:]
                seq = []
            else:
                seq.append(line.strip())
        if header is not None:
            yield header, ''.join(seq)

def fasta_lengths(path):
    lengths = {}
    duplicates = []
    for header, seq in fasta_records(path):
        seq_id = header.split()[0]
        if seq_id in lengths:
            duplicates.append(seq_id)
        lengths[seq_id] = len(seq)
    return lengths, duplicates

def read_metric_table(path):
    metrics = {}
    if not path.exists():
        return metrics
    with path.open(newline='', errors='replace') as handle:
        reader = csv.DictReader(handle, delimiter=chr(9))
        for row in reader:
            if 'metric' in row and 'value' in row:
                metrics[row['metric']] = row['value']
    return metrics

def read_dsx_audit(path):
    if not path.exists():
        return []
    with path.open(newline='', errors='replace') as handle:
        return list(csv.DictReader(handle, delimiter=chr(9)))

def read_eggnog_rows(path):
    rows = []
    if not path.exists():
        return rows
    with path.open(newline='', errors='replace') as handle:
        reader = csv.DictReader(handle, delimiter=chr(9))
        for row in reader:
            query = row.get('query') or row.get('#query') or row.get('protein_id') or ''
            if query:
                row['query'] = query
                rows.append(row)
    return rows

def get_first(row, names):
    for name in names:
        if name in row:
            return row.get(name, '')
    return ''

def split_terms(value):
    value = clean(value)
    if not meaningful(value):
        return []
    terms = []
    for chunk in value.replace(';', ',').split(','):
        chunk = chunk.strip()
        if meaningful(chunk):
            terms.append(chunk)
    return terms

def parse_gff3_attrs(text):
    attrs = {}
    for part in text.strip().strip(';').split(';'):
        if not part:
            continue
        if '=' in part:
            key, val = part.split('=', 1)
            attrs[key] = unquote(val)
    return attrs

def parse_gff3_models(path):
    genes = {}
    transcripts = {}
    if not path.exists():
        return genes, transcripts
    with path.open(errors='replace') as handle:
        for line in handle:
            if not line.strip() or line.startswith('#'):
                continue
            fields = line.rstrip(chr(10)).split(chr(9))
            if len(fields) != 9:
                continue
            seqid, source, feature, start, end, score, strand, phase, attr_text = fields
            attrs = parse_gff3_attrs(attr_text)
            if feature == 'gene' and attrs.get('ID'):
                genes[attrs['ID']] = {
                    'gene_id': attrs.get('ID', ''),
                    'gene_symbol': attrs.get('gene_symbol') or attrs.get('Name', ''),
                    'product': attrs.get('product', ''),
                    'curated_model_type': attrs.get('structure', ''),
                    'structural_interval': '{}:{}-{}({})'.format(seqid, start, end, strand),
                    'source': source,
                }
            if feature in {'mRNA', 'transcript'} and attrs.get('ID'):
                transcripts[attrs['ID']] = {
                    'transcript_id': attrs.get('ID', ''),
                    'gene_id': attrs.get('Parent', ''),
                    'gene_symbol': attrs.get('gene_symbol') or attrs.get('Name', ''),
                    'product': attrs.get('product', ''),
                }
    return genes, transcripts

def sha256_file(path):
    h = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

protein_lengths, protein_duplicates = fasta_lengths(protein_fasta)
cds_lengths, cds_duplicates = fasta_lengths(cds_fasta)
dsx_protein_lengths, _ = fasta_lengths(dsx_protein_fasta)
dsx_cds_lengths, _ = fasta_lengths(dsx_cds_fasta)

eggnog_rows_all = read_eggnog_rows(eggnog_combined)
protein_ids = set(protein_lengths)
eggnog_rows = [row for row in eggnog_rows_all if row.get('query') in protein_ids]
annotation_ids = {row['query'] for row in eggnog_rows}
missing_from_eggnog = sorted(protein_ids - annotation_ids)
extra_in_eggnog = sorted(annotation_ids - protein_ids)

eggnog_metrics = read_metric_table(eggnog_summary)
phase2_metrics = read_metric_table(phase2_summary)
phase1_metrics = read_metric_table(phase1_summary)
dsx_audit_rows = read_dsx_audit(dsx_audit)
dsx_status = {row.get('target_id', ''): row.get('propagation_status', '') for row in dsx_audit_rows}

genes, transcripts = parse_gff3_models(gff3)
patch_genes, patch_transcripts = parse_gff3_models(dsx_gff3)
genes.update(patch_genes)
transcripts.update(patch_transcripts)

cleaned_fields = [
    'species', 'assembly_name', 'protein_id', 'seed_ortholog', 'evalue', 'score',
    'eggNOG_OGs', 'max_annot_lvl', 'COG_category', 'Description',
    'Preferred_name', 'GOs', 'EC', 'KEGG_ko', 'KEGG_Pathway', 'KEGG_Module',
    'KEGG_Reaction', 'KEGG_rclass', 'BRITE', 'KEGG_TC', 'CAZy',
    'BiGG_Reaction', 'PFAMs', 'source_file'
]
with cleaned_out.open('w', newline='') as handle:
    writer = csv.DictWriter(handle, fieldnames=cleaned_fields, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    for row in sorted(eggnog_rows, key=lambda r: r.get('query', '')):
        writer.writerow({
            'species': species,
            'assembly_name': assembly_name,
            'protein_id': row.get('query', ''),
            'seed_ortholog': get_first(row, ['seed_ortholog']),
            'evalue': get_first(row, ['evalue']),
            'score': get_first(row, ['score']),
            'eggNOG_OGs': get_first(row, ['eggNOG_OGs']),
            'max_annot_lvl': get_first(row, ['max_annot_lvl']),
            'COG_category': get_first(row, ['COG_category']),
            'Description': get_first(row, ['Description', 'description']),
            'Preferred_name': get_first(row, ['Preferred_name', 'preferred_name']),
            'GOs': get_first(row, ['GOs', 'GO_terms']),
            'EC': get_first(row, ['EC']),
            'KEGG_ko': get_first(row, ['KEGG_ko']),
            'KEGG_Pathway': get_first(row, ['KEGG_Pathway']),
            'KEGG_Module': get_first(row, ['KEGG_Module']),
            'KEGG_Reaction': get_first(row, ['KEGG_Reaction']),
            'KEGG_rclass': get_first(row, ['KEGG_rclass']),
            'BRITE': get_first(row, ['BRITE']),
            'KEGG_TC': get_first(row, ['KEGG_TC']),
            'CAZy': get_first(row, ['CAZy']),
            'BiGG_Reaction': get_first(row, ['BiGG_Reaction']),
            'PFAMs': get_first(row, ['PFAMs', 'PFAM']),
            'source_file': get_first(row, ['_source_file']),
        })

total_proteins = len(protein_ids)
annotated_proteins = len(annotation_ids & protein_ids)
without_annotation = len(missing_from_eggnog)
percent_with = (100.0 * annotated_proteins / total_proteins) if total_proteins else 0.0
percent_without = (100.0 * without_annotation / total_proteins) if total_proteins else 0.0

accounting_rows = [
    ('species', species),
    ('assembly_name', assembly_name),
    ('total_proteins_in_fasta', total_proteins),
    ('proteins_with_eggnog_annotation', annotated_proteins),
    ('proteins_without_eggnog_annotation', without_annotation),
    ('percent_with_annotation', '{:.4f}'.format(percent_with)),
    ('percent_without_annotation', '{:.4f}'.format(percent_without)),
    ('duplicate_protein_ids', len(protein_duplicates)),
    ('duplicate_cds_ids', len(cds_duplicates)),
    ('cds_sequences_in_fasta', len(cds_lengths)),
    ('extra_ids_in_eggnog_output', len(extra_in_eggnog)),
    ('missing_from_eggnog_output_count', len(missing_from_eggnog)),
    ('missing_from_eggnog_output_ids', ','.join(missing_from_eggnog[:500]) if missing_from_eggnog else 'none'),
]
with accounting_out.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['metric', 'value'])
    writer.writerows(accounting_rows)

annotation_by_id = {row['query']: row for row in eggnog_rows}
with dsx_out.open('w', newline='') as handle:
    fieldnames = [
        'protein_id', 'gene_id', 'gene_symbol', 'curated_model_type',
        'structural_interval', 'protein_length_aa', 'cds_length_nt',
        'eggnog_propagation_status', 'eggnog_preferred_name',
        'eggnog_description', 'GO_terms', 'KEGG_terms', 'COG_category',
        'PFAMs', 'PF00751_in_eggnog_PFAMs', 'notes'
    ]
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    for protein_id in dsx_ids:
        transcript = transcripts.get(protein_id, {})
        gene_id = transcript.get('gene_id', '')
        gene = genes.get(gene_id, {})
        row = annotation_by_id.get(protein_id, {})
        pfams = get_first(row, ['PFAMs', 'PFAM'])
        writer.writerow({
            'protein_id': protein_id,
            'gene_id': gene_id,
            'gene_symbol': gene.get('gene_symbol') or transcript.get('gene_symbol', ''),
            'curated_model_type': gene.get('curated_model_type', ''),
            'structural_interval': gene.get('structural_interval', ''),
            'protein_length_aa': protein_lengths.get(protein_id, dsx_protein_lengths.get(protein_id, '')),
            'cds_length_nt': cds_lengths.get(protein_id, dsx_cds_lengths.get(protein_id, '')),
            'eggnog_propagation_status': dsx_status.get(protein_id, 'NOT_AUDITED'),
            'eggnog_preferred_name': get_first(row, ['Preferred_name', 'preferred_name']),
            'eggnog_description': get_first(row, ['Description', 'description']),
            'GO_terms': get_first(row, ['GOs', 'GO_terms']),
            'KEGG_terms': get_first(row, ['KEGG_ko']),
            'COG_category': get_first(row, ['COG_category']),
            'PFAMs': pfams,
            'PF00751_in_eggnog_PFAMs': 'YES' if 'PF00751' in pfams else 'NO',
            'notes': 'Curated SQ8 dsx target; PF00751 status here reflects EggNOG PFAM field only, not the independent SQ7 HMMER validation.',
        })

go_counter = Counter()
pfam_counter = Counter()
cog_counter = Counter()
summary_counts = Counter()
for row in eggnog_rows:
    if meaningful(get_first(row, ['GOs', 'GO_terms'])):
        summary_counts['proteins_with_GO'] += 1
        go_counter.update(split_terms(get_first(row, ['GOs', 'GO_terms'])))
    if meaningful(get_first(row, ['KEGG_ko'])):
        summary_counts['proteins_with_KEGG_ko'] += 1
    if meaningful(get_first(row, ['PFAMs', 'PFAM'])):
        summary_counts['proteins_with_PFAM'] += 1
        pfam_counter.update(split_terms(get_first(row, ['PFAMs', 'PFAM'])))
    if meaningful(get_first(row, ['COG_category'])):
        summary_counts['proteins_with_COG'] += 1
        for c in get_first(row, ['COG_category']):
            if c not in {'-', ',', ' ', ''}:
                cog_counter[c] += 1
    if meaningful(get_first(row, ['EC'])):
        summary_counts['proteins_with_EC'] += 1

with category_out.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['summary_type', 'term', 'count'])
    for key in ['proteins_with_GO', 'proteins_with_KEGG_ko', 'proteins_with_PFAM', 'proteins_with_COG', 'proteins_with_EC']:
        writer.writerow(['coverage_metric', key, summary_counts[key]])
    for term, count in cog_counter.most_common(50):
        writer.writerow(['top_COG_category', term, count])
    for term, count in pfam_counter.most_common(50):
        writer.writerow(['top_PFAM', term, count])
    for term, count in go_counter.most_common(50):
        writer.writerow(['top_GO', term, count])

phase2_status = phase2_metrics.get('overall_status', 'NA')
dsx_missing = [row.get('target_id', '') for row in dsx_audit_rows if row.get('propagation_status') == 'MISSING']
overall_status = 'PASS' if phase2_status == 'PASS' and not dsx_missing and total_proteins > 0 and annotated_proteins > 0 else 'FAIL'
summary_rows = [
    ('species', species),
    ('assembly_name', assembly_name),
    ('resource_role', resource_role),
    ('phase1_overall_status', phase1_metrics.get('overall_status', 'NA')),
    ('phase2_overall_status', phase2_status),
    ('total_proteins_in_fasta', total_proteins),
    ('proteins_with_eggnog_annotation', annotated_proteins),
    ('proteins_without_eggnog_annotation', without_annotation),
    ('percent_with_annotation', '{:.4f}'.format(percent_with)),
    ('eggnog_annotation_rows_cleaned', len(eggnog_rows)),
    ('dsx_targets_checked', len(dsx_ids)),
    ('dsx_targets_missing', len(dsx_missing)),
    ('missing_dsx_ids', ','.join(dsx_missing) if dsx_missing else 'none'),
    ('overall_status', overall_status),
]
with summary_out.open('w', newline='') as handle:
    writer = csv.writer(handle, delimiter=chr(9), lineterminator=chr(10))
    writer.writerow(['metric', 'value'])
    writer.writerows(summary_rows)

with status_out.open('w') as handle:
    handle.write('STATUS={}\\n'.format(overall_status))
    handle.write('STAGE=functional_annotation_phase3_summary\\n')
    handle.write('SUMMARY=Phase 3 generated cleaned EggNOG annotations, protein accounting, dsx functional summary, functional category counts, final bundle manifest, and human-readable findings for {}.\\n'.format(species))

with findings_out.open('w') as handle:
    handle.write('Functional annotation final summary for {}\\n'.format(species))
    handle.write('=' * (42 + len(species)) + '\\n\\n')
    handle.write('Assembly/name: {}\\n'.format(assembly_name))
    handle.write('Resource role: {}\\n\\n'.format(resource_role))
    handle.write('Protein accounting\\n')
    handle.write('------------------\\n')
    handle.write('Total proteins in FASTA: {}\\n'.format(total_proteins))
    handle.write('Proteins with EggNOG annotation: {} ({:.2f}%)\\n'.format(annotated_proteins, percent_with))
    handle.write('Proteins without EggNOG annotation: {} ({:.2f}%)\\n'.format(without_annotation, percent_without))
    handle.write('Duplicate protein IDs: {}\\n'.format(len(protein_duplicates)))
    handle.write('Extra IDs in EggNOG output: {}\\n\\n'.format(len(extra_in_eggnog)))
    handle.write('Curated dsx propagation\\n')
    handle.write('-----------------------\\n')
    for target in dsx_ids:
        handle.write('{}: {}\\n'.format(target, dsx_status.get(target, 'NOT_AUDITED')))
    handle.write('\\nOutputs\\n-------\\n')
    for path in [cleaned_out, accounting_out, dsx_out, category_out, bundle_out, summary_out, status_out]:
        handle.write('{}\\n'.format(path.name))

bundle_rows = []

def add_bundle(role, path, original_path='', notes=''):
    path = Path(path)
    if path.exists() and path.is_file():
        checksum = sha256_file(path)
        size = path.stat().st_size
        exists = 'yes'
    else:
        checksum = 'NA'
        size = 'NA'
        exists = 'no'
    bundle_rows.append({
        'file_role': role,
        'path': str(original_path or path),
        'staged_name': path.name,
        'exists_in_phase3_workdir': exists,
        'size_bytes': size,
        'sha256': checksum,
        'notes': notes,
    })

add_bundle('input_merged_gff3', gff3, orig_gff3, 'Structural annotation used for this species')
add_bundle('input_merged_gtf', gtf, orig_gtf, 'GTF paired with structural annotation')
add_bundle('input_protein_fasta', protein_fasta, orig_protein_fasta, 'Protein FASTA annotated by EggNOG')
add_bundle('input_cds_fasta', cds_fasta, orig_cds_fasta, 'CDS FASTA paired with protein FASTA')
add_bundle('input_curated_dsx_patch_gff3', dsx_gff3, orig_dsx_gff3, 'Patch-only curated dsx structural annotation')
add_bundle('input_curated_dsx_patch_protein_fasta', dsx_protein_fasta, orig_dsx_protein_fasta, 'Patch-only curated dsx proteins')
add_bundle('input_curated_dsx_patch_cds_fasta', dsx_cds_fasta, orig_dsx_cds_fasta, 'Patch-only curated dsx CDS')
add_bundle('input_functional_manifest', functional_manifest, '', 'Functional annotation manifest')
add_bundle('input_phase1_summary', phase1_summary, '', 'Phase 1 manifest/path/FASTA summary')
add_bundle('input_eggnog_summary', eggnog_summary, '', 'Phase 2 EggNOG run summary')
add_bundle('input_eggnog_combined_annotations', eggnog_combined, '', 'Combined EggNOG annotation rows')
add_bundle('input_dsx_propagation_audit', dsx_audit, '', 'Phase 2 dsx propagation audit')
add_bundle('input_phase2_summary', phase2_summary, '', 'Phase 2 summary')
for role, path in [
    ('output_cleaned_eggnog_table', cleaned_out),
    ('output_protein_accounting', accounting_out),
    ('output_curated_dsx_functional_summary', dsx_out),
    ('output_functional_category_summary', category_out),
    ('output_findings_report', findings_out),
    ('output_phase3_summary', summary_out),
    ('output_phase3_status', status_out),
]:
    add_bundle(role, path, '', 'Generated by Phase 3')

with bundle_out.open('w', newline='') as handle:
    fieldnames = ['file_role', 'path', 'staged_name', 'exists_in_phase3_workdir', 'size_bytes', 'sha256', 'notes']
    writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter=chr(9), lineterminator=chr(10))
    writer.writeheader()
    writer.writerows(bundle_rows)

if overall_status != 'PASS':
    raise SystemExit('ERROR: functional Phase 3 summary status is {}'.format(overall_status))
PY
  """
}

process ANNOTATION_BUNDLE {
  tag { gmeta.id }
  label 'annot'
  publishDir { "${params.outdir}/${gmeta.id}/20_annotation/99_bundle" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(gmeta), path(genome_fa), path(evidence_files)

  output:
    tuple val(gmeta), path("bundle"), emit: bundle

  script:
  """
  set -euo pipefail
  mkdir -p bundle/evidence
  cp ${genome_fa} bundle/${gmeta.id}.softmasked_or_final.genome.fa

  for f in ${evidence_files.join(' ')}; do
    cp -L \$f bundle/evidence/ || true
  done

  find bundle -type f | sort > bundle/annotation_bundle_manifest.txt

  cat > bundle/README.annotation_bundle.txt <<TXT
Genome Build annotation bundle for ${gmeta.id}
=============================================

Contents
--------
- ${gmeta.id}.softmasked_or_final.genome.fa
- evidence/*
- annotation_bundle_manifest.txt

Interpretation
--------------
This bundle separates annotation evidence from final structural annotation.
Evidence can include Iso-Seq, short-read RNA-seq with STAR alignment, StringTie transcript evidence, optional protein homology, and optional BRAKER3 prediction.

Review order
------------------------
1. Check STAR Log.final.out files and RNA-seq BAM coverage.
2. Review Iso-Seq merged StringTie structures when Iso-Seq evidence is present.
3. Review RNA-seq merged StringTie structures for broader tissue/developmental support.
4. Add or validate protein evidence before enabling BRAKER3 as the final structural annotation stage.
TXT
  """
}

process MULTIQC_REPORT {
  tag 'multiqc'
  label 'report'
  publishDir { "${params.outdir}/90_reports" }, mode: params.publishMode, overwrite: true

  input:
    path(report_inputs, stageAs: 'multiqc_inputs??/*')

  output:
    path("multiqc"), emit: report_dir

  script:
  """
  set -euo pipefail

  module load python/anaconda/3.11.7 || true

  MULTIQC_BIN="${params.multiqc_bin}"
  test -x "\$MULTIQC_BIN"

  mkdir -p multiqc multiqc_custom

  echo "=== MULTIQC_REPORT input manifest ===" | tee multiqc/multiqc_input_manifest.txt
  echo "PWD=\$PWD" | tee -a multiqc/multiqc_input_manifest.txt
  echo "OUTDIR=${params.outdir}" | tee -a multiqc/multiqc_input_manifest.txt
  echo | tee -a multiqc/multiqc_input_manifest.txt

  echo "=== Staged files under MULTIQC_REPORT workdir ===" | tee -a multiqc/multiqc_input_manifest.txt
  find -L . -maxdepth 12 -type f \
    ! -path './multiqc/*' \
    ! -path './multiqc_custom/*' \
    ! -name '.command.*' \
    | sort | tee -a multiqc/multiqc_input_manifest.txt

  echo | tee -a multiqc/multiqc_input_manifest.txt
  echo "=== Building MultiQC custom-content tables ===" | tee -a multiqc/multiqc_input_manifest.txt

  python3 - <<'PY'
from pathlib import Path
import csv

outdir = Path("${params.outdir}")
search_roots = [Path(".")]
if outdir.exists():
    search_roots.append(outdir)

def iter_named_files(filename):
    seen = set()
    for root in search_roots:
        try:
            hits = sorted(root.rglob(filename))
        except Exception:
            hits = []
        for p in hits:
            s = str(p)
            if "/multiqc/" in s or "/multiqc_custom/" in s:
                continue
            try:
                key = str(p.resolve())
            except Exception:
                key = str(p)
            if key in seen:
                continue
            seen.add(key)
            yield p

def infer_sample(path):
    parts = list(path.parts)

    # Published assembly QC path:
    # results/<run_tag>/<genome_id>/06_assembly_qc/qc/assembly_basic_stats.tsv
    for i, part in enumerate(parts):
        if part == "06_assembly_qc" and i > 0:
            return parts[i-1]

    # Published read QC path:
    # results/<run_tag>/<genome_id>/01_read_qc/reads.qc/read_length_summary.tsv
    for i, part in enumerate(parts):
        if part == "01_read_qc" and i > 0:
            return parts[i-1]

    # Custom-content filenames from current process definitions.
    name = path.name
    for suffix in ["_assembly_basic_stats_mqc.tsv", "_read_length_summary_mqc.tsv"]:
        if name.endswith(suffix):
            return name[:-len(suffix)]

    # Workdir fallback for staged qc/reads.qc directories.
    if path.parent.name in ["qc", "reads.qc"]:
        parent = path.parent.parent.name
        if parent and not parent.startswith("multiqc_inputs"):
            return parent

    return path.parent.name or path.stem

def parse_metric_value_tsv(path):
    vals = {}
    try:
        with path.open() as handle:
            reader = csv.DictReader(handle, delimiter=chr(9))
            if not reader.fieldnames:
                return vals
            fields = [f.strip() for f in reader.fieldnames]
            if "metric" not in fields or "value" not in fields:
                return vals
            for rec in reader:
                metric = (rec.get("metric") or "").strip()
                value = (rec.get("value") or "").strip()
                if metric:
                    vals[metric] = value
    except Exception as e:
        print(f"WARNING: could not parse {path}: {e}")
    return vals

def write_table(out_path, section_id, section_name, description, rows):
    metrics = []
    for sample, vals, src in rows:
        for m in vals:
            if m not in metrics:
                metrics.append(m)

    with out_path.open("w", newline="") as handle:
        print(f"# id: {section_id}", file=handle)
        print(f"# section_name: {section_name}", file=handle)
        print(f"# description: {description}", file=handle)
        print("# plot_type: table", file=handle)

        writer = csv.writer(handle, delimiter=chr(9))
        writer.writerow(["sample"] + metrics)
        for sample, vals, src in rows:
            writer.writerow([sample] + [vals.get(m, "") for m in metrics])

    return metrics

assembly_rows = []
for p in iter_named_files("assembly_basic_stats.tsv"):
    vals = parse_metric_value_tsv(p)
    if vals:
        assembly_rows.append((infer_sample(p), vals, str(p)))

read_rows = []
for p in iter_named_files("read_length_summary.tsv"):
    vals = parse_metric_value_tsv(p)
    if vals:
        read_rows.append((infer_sample(p), vals, str(p)))

# Copy through any pre-existing *_mqc.tsv files if they exist.
custom_existing = []
for root in search_roots:
    try:
        for p in sorted(root.rglob("*_mqc.tsv")):
            s = str(p)
            if "/multiqc/" in s or "/multiqc_custom/" in s:
                continue
            custom_existing.append(p)
    except Exception:
        pass

for p in custom_existing:
    dest = Path("multiqc_custom") / p.name
    if not dest.exists():
        try:
            dest.write_text(p.read_text())
        except Exception as e:
            print(f"WARNING: could not copy existing custom file {p}: {e}")

if assembly_rows:
    metrics = write_table(
        Path("multiqc_custom/assembly_basic_stats_mqc.tsv"),
        "assembly_basic_stats",
        "Assembly basic stats",
        "Basic contiguity metrics generated from ASSEMBLY_QC assembly_basic_stats.tsv files.",
        assembly_rows,
    )
    print(f"Wrote assembly custom table with {len(assembly_rows)} rows and {len(metrics)} metrics")
else:
    print("WARNING: no assembly_basic_stats.tsv files found")

if read_rows:
    metrics = write_table(
        Path("multiqc_custom/ont_read_length_summary_mqc.tsv"),
        "ont_read_length_summary",
        "ONT read length summary",
        "Read length metrics generated from READ_QC read_length_summary.tsv files.",
        read_rows,
    )
    print(f"Wrote read-length custom table with {len(read_rows)} rows and {len(metrics)} metrics")
else:
    print("WARNING: no read_length_summary.tsv files found")

with Path("multiqc/multiqc_custom_sources.tsv").open("w", newline="") as handle:
    writer = csv.writer(handle, delimiter=chr(9))
    writer.writerow(["table", "sample", "source"])
    for sample, vals, src in assembly_rows:
        writer.writerow(["assembly_basic_stats", sample, src])
    for sample, vals, src in read_rows:
        writer.writerow(["ont_read_length_summary", sample, src])
PY

  echo | tee -a multiqc/multiqc_input_manifest.txt
  echo "=== Generated MultiQC custom-content files ===" | tee -a multiqc/multiqc_input_manifest.txt
  find multiqc_custom -maxdepth 2 -type f | sort | tee -a multiqc/multiqc_input_manifest.txt

  echo | tee -a multiqc/multiqc_input_manifest.txt
  echo "=== Running MultiQC ===" | tee -a multiqc/multiqc_input_manifest.txt
  "\$MULTIQC_BIN" multiqc_custom . -o multiqc --force

  test -s multiqc/multiqc_report.html
  """
}

process ASSEMBLY_OUTPUT_FRAGMENT {
  tag { "${meta.id}:${stage}" }
  label 'qc'

  input:
    tuple val(meta), val(stage), path(fasta), val(is_final)

  output:
    path("${meta.id}.${stage}.assembly_manifest_fragment.tsv"), emit: fragment

  script:
  def runTag = params.run_tag
  def polishStrategy = params.polish_strategy
  def outdir = params.outdir
  """
  set -euo pipefail
  python3 - "${meta.id}" "${meta.species}" "${runTag}" "${polishStrategy}" "${stage}" "${is_final}" "${outdir}" "${fasta}" <<'PY' > ${meta.id}.${stage}.assembly_manifest_fragment.tsv
from pathlib import Path
import hashlib, sys
from datetime import datetime, timezone

genome_id, species, run_tag, polish_strategy, stage, is_final, outdir, fasta = sys.argv[1:9]
fasta_path = Path(fasta)

def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

def published_path(stage, name):
    base = Path(outdir) / genome_id
    if stage == 'flye':
        return base / '02_assembly_flye' / 'assembly.fasta'
    if stage == 'purged':
        return base / '03_purge_dups' / 'purged.fa'
    if stage == 'racon':
        return base / '04_polish_racon' / 'racon.fasta'
    if stage == 'medaka':
        return base / '05_polish_medaka' / 'consensus.fasta'
    if stage == 'hifiasm_primary':
        return base / 'assembly_stages' / '01b_hifiasm_ont' / name
    if stage == 'final_assembly':
        if name == 'assembly.fasta':
            return base / '02_assembly_flye' / name
        if name == 'purged.fa':
            return base / '03_purge_dups' / name
        if name == 'racon.fasta':
            return base / '04_polish_racon' / name
        if name == 'consensus.fasta':
            return base / '05_polish_medaka' / name
        if 'hifiasm_ont' in name:
            return base / '02_assembly_hifiasm_ont' / name
    return base / 'assembly_stages' / stage / name

assembler = 'hifiasm_ont' if stage == 'hifiasm_primary' else 'Flye'
if stage in ['purged', 'racon', 'medaka', 'final_assembly']:
    assembler = 'Flye'
published = published_path(stage, fasta_path.name)
created_at = datetime.now(timezone.utc).isoformat()
print('genome_id\tspecies\trun_tag\tassembler\tpolish_strategy\tstage\tfasta_path\tsize_bytes\tsha256\tis_final\tcreated_at')
print('\\t'.join([
    genome_id,
    species,
    run_tag,
    assembler,
    polish_strategy,
    stage,
    str(published),
    str(fasta_path.stat().st_size),
    sha256(fasta_path),
    str(is_final).lower(),
    created_at,
]))
PY
  """
}

process MERGE_ASSEMBLY_OUTPUTS {
  label 'qc'
  publishDir { "${workflow.projectDir}/manifests/runs/${params.run_tag}" }, mode: params.publishMode, overwrite: true

  input:
    path fragments

  output:
    path("assembly_outputs.tsv"), emit: manifest

  script:
  """
  set -euo pipefail
  python3 - ${fragments.join(' ')} <<'PY'
from pathlib import Path
import csv, sys

out = Path('assembly_outputs.tsv')
rows = []
header = None
seen = set()
for frag in sorted(Path(p) for p in sys.argv[1:]):
    with frag.open(newline='') as handle:
        reader = csv.DictReader(handle, delimiter='\\t')
        if header is None:
            header = reader.fieldnames
        for row in reader:
            key = (row.get('genome_id',''), row.get('run_tag',''), row.get('stage',''), row.get('fasta_path',''))
            if key not in seen:
                seen.add(key)
                rows.append(row)
if header is None:
    header = ['genome_id','species','run_tag','assembler','polish_strategy','stage','fasta_path','size_bytes','sha256','is_final','created_at']
rows.sort(key=lambda r: (r.get('genome_id',''), r.get('run_tag',''), r.get('stage',''), r.get('fasta_path','')))
tmp = out.with_suffix('.tmp')
with tmp.open('w', newline='') as handle:
    writer = csv.DictWriter(handle, fieldnames=header, delimiter='\\t', lineterminator='\\n')
    writer.writeheader()
    writer.writerows(rows)
tmp.replace(out)
PY
  """
}

process ASSEMBLY_CANDIDATE_COMPARISON {
  tag { meta.id }
  label 'qc'
  publishDir { "${params.outdir}/${meta.id}" }, mode: params.publishMode, overwrite: true

  input:
    tuple val(meta), path(flye_qc), path(flye_mapping_qc), path(hifiasm_qc), path(hifiasm_mapping_qc)

  output:
    tuple val(meta), path("assembly_candidate_comparison.tsv"), emit: comparison

  script:
  """
  set -euo pipefail
  python3 - "${meta.id}" "${flye_qc}" "${flye_mapping_qc}" "${hifiasm_qc}" "${hifiasm_mapping_qc}" <<'PY' > assembly_candidate_comparison.tsv
from pathlib import Path
import csv
import sys

genome_id, flye_qc, flye_mapping_qc, hifiasm_qc, hifiasm_mapping_qc = sys.argv[1:6]

def read_metric_value(path):
    vals = {}
    path = Path(path)
    if not path.exists():
        return vals
    with path.open(newline='') as handle:
        reader = csv.DictReader(handle, delimiter='\\t')
        for row in reader:
            metric = row.get('metric', '')
            value = row.get('value', '')
            if metric:
                vals[metric] = value
    return vals

def read_one_row(path):
    path = Path(path)
    if not path.exists():
        return {}
    with path.open(newline='') as handle:
        reader = csv.DictReader(handle, delimiter='\\t')
        for row in reader:
            return row
    return {}

flye_stats = read_metric_value(Path(flye_qc) / 'assembly_basic_stats.tsv')
flye_map = read_one_row(Path(flye_mapping_qc) / f'{genome_id}_final_read_mapping_stats_raw.tsv')
hifiasm_stats = read_one_row(Path(hifiasm_qc) / f'{genome_id}_hifiasm_primary_assembly_stage_stats_raw.tsv')
hifiasm_map = read_one_row(Path(hifiasm_mapping_qc) / f'{genome_id}_final_read_mapping_stats_raw.tsv')

rows = [
    ('flye_final', 'Flye', flye_stats, flye_map),
    ('hifiasm_primary', 'hifiasm_ont', hifiasm_stats, hifiasm_map),
]
fields = [
    'genome_id', 'candidate', 'assembler', 'stage', 'is_final',
    'n_contigs', 'total_bp', 'n50', 'largest_contig',
    'mapping_rate_percent', 'aligned_query_bases_percent_of_input',
    'aligned_query_bases_per_assembly_bp', 'mean_mapq_primary',
]
print('\\t'.join(fields))
for candidate, assembler, stats, mapping in rows:
    is_final = 'true' if candidate == 'flye_final' else 'false'
    stage = 'final_assembly' if candidate == 'flye_final' else 'hifiasm_primary'
    row = {
        'genome_id': genome_id,
        'candidate': candidate,
        'assembler': assembler,
        'stage': stage,
        'is_final': is_final,
        'n_contigs': stats.get('n_contigs', ''),
        'total_bp': stats.get('total_bp', ''),
        'n50': stats.get('n50', ''),
        'largest_contig': stats.get('largest_contig', ''),
        'mapping_rate_percent': mapping.get('mapping_rate_percent', ''),
        'aligned_query_bases_percent_of_input': mapping.get('aligned_query_bases_percent_of_input', ''),
        'aligned_query_bases_per_assembly_bp': mapping.get('aligned_query_bases_per_assembly_bp', ''),
        'mean_mapq_primary': mapping.get('mean_mapq_primary', ''),
    }
    print('\\t'.join(row[f] for f in fields))
PY
  """
}

process REPEAT_OUTPUT_FRAGMENT {
  tag { meta.id }
  label 'repeat'

  input:
    tuple val(meta), path(repeat_dir)

  output:
    path("${meta.id}.repeatmasker.repeat_manifest_fragment.tsv"), emit: fragment

  script:
  def runTag = params.run_tag
  def outdir = params.outdir
  """
  set -euo pipefail
  python3 - "${meta.id}" "${meta.species}" "${runTag}" "${outdir}" "${repeat_dir}" <<'PY' > ${meta.id}.repeatmasker.repeat_manifest_fragment.tsv
from pathlib import Path
import hashlib, sys
from datetime import datetime, timezone

genome_id, species, run_tag, outdir, repeat_dir = sys.argv[1:6]
root = Path(repeat_dir)

def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

rows = []
for path in sorted(root.glob('*.fa*')):
    if not path.is_file():
        continue
    stage = 'repeatmasker_softmasked' if path.name.endswith('.softmasked.fa') else 'repeatmasker'
    published = Path(outdir) / genome_id / '08_repeatmasker' / 'repeatmasker' / path.name
    rows.append((stage, published, path, str(stage == 'repeatmasker_softmasked').lower()))

print('genome_id\\tspecies\\trun_tag\\tstage\\tfasta_path\\tsize_bytes\\tsha256\\tis_final\\tcreated_at')
created_at = datetime.now(timezone.utc).isoformat()
for stage, published, path, is_final in rows:
    print('\\t'.join([genome_id, species, run_tag, stage, str(published), str(path.stat().st_size), sha256(path), is_final, created_at]))
PY
  """
}

process MERGE_REPEAT_OUTPUTS {
  label 'repeat'
  publishDir { "${workflow.projectDir}/manifests/runs/${params.run_tag}" }, mode: params.publishMode, overwrite: true

  input:
    path fragments

  output:
    path("repeat_outputs.tsv"), emit: manifest

  script:
  """
  set -euo pipefail
  python3 - ${fragments.join(' ')} <<'PY'
from pathlib import Path
import csv, sys
out = Path('repeat_outputs.tsv')
header = ['genome_id','species','run_tag','stage','fasta_path','size_bytes','sha256','is_final','created_at']
rows = []
seen = set()
for frag in sorted(Path(p) for p in sys.argv[1:]):
    with frag.open(newline='') as handle:
        for row in csv.DictReader(handle, delimiter='\\t'):
            key = (row.get('genome_id',''), row.get('run_tag',''), row.get('stage',''), row.get('fasta_path',''))
            if key not in seen:
                seen.add(key)
                rows.append(row)
rows.sort(key=lambda r: (r.get('genome_id',''), r.get('run_tag',''), r.get('stage',''), r.get('fasta_path','')))
tmp = out.with_suffix('.tmp')
with tmp.open('w', newline='') as handle:
    writer = csv.DictWriter(handle, fieldnames=header, delimiter='\\t', lineterminator='\\n')
    writer.writeheader()
    writer.writerows(rows)
tmp.replace(out)
PY
  """
}

process STRUCTURAL_OUTPUT_FRAGMENT {
  tag { gmeta.id }
  label 'annot'

  input:
    tuple val(gmeta), path(braker_dir)

  output:
    path("${gmeta.id}.braker3.structural_manifest_fragment.tsv"), emit: fragment

  script:
  def runTag = params.run_tag
  def outdir = params.outdir
  """
  set -euo pipefail
  python3 - "${gmeta.id}" "${gmeta.species}" "${runTag}" "${outdir}" "${braker_dir}" <<'PY' > ${gmeta.id}.braker3.structural_manifest_fragment.tsv
from pathlib import Path
import hashlib, sys
from datetime import datetime, timezone

genome_id, species, run_tag, outdir, braker_dir = sys.argv[1:6]
root = Path(braker_dir)

def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

patterns = {
    'gff3': ['braker.gff3', '*.gff3'],
    'gtf': ['braker.gtf', '*.gtf'],
    'protein_fasta': ['augustus.hints.aa', '*.aa', '*.faa'],
    'cds_fasta': ['augustus.hints.codingseq', '*.codingseq', '*.cds', '*.ffn'],
}
selected = {}
for artifact, pats in patterns.items():
    matches = []
    for pat in pats:
        matches.extend([p for p in root.rglob(pat) if p.is_file()])
    if matches:
        selected[artifact] = sorted(set(matches), key=lambda p: (len(p.parts), str(p)))[0]

print('genome_id\\tspecies\\trun_tag\\tstage\\tartifact\\tpath\\tsize_bytes\\tsha256\\tis_final\\tcreated_at')
created_at = datetime.now(timezone.utc).isoformat()
for artifact, path in selected.items():
    rel = path.relative_to(root)
    published = Path(outdir) / genome_id / '20_annotation' / '30_braker3' / 'braker3' / rel
    print('\\t'.join([genome_id, species, run_tag, 'braker3', artifact, str(published), str(path.stat().st_size), sha256(path), 'true', created_at]))
PY
  """
}

process MERGE_STRUCTURAL_OUTPUTS {
  label 'annot'
  publishDir { "${workflow.projectDir}/manifests/runs/${params.run_tag}" }, mode: params.publishMode, overwrite: true

  input:
    path fragments

  output:
    path("structural_annotation_outputs.tsv"), emit: manifest

  script:
  """
  set -euo pipefail
  python3 - ${fragments.join(' ')} <<'PY'
from pathlib import Path
import csv, sys
out = Path('structural_annotation_outputs.tsv')
header = ['genome_id','species','run_tag','stage','artifact','path','size_bytes','sha256','is_final','created_at']
rows = []
seen = set()
for frag in sorted(Path(p) for p in sys.argv[1:]):
    with frag.open(newline='') as handle:
        for row in csv.DictReader(handle, delimiter='\\t'):
            key = (row.get('genome_id',''), row.get('run_tag',''), row.get('stage',''), row.get('artifact',''), row.get('path',''))
            if key not in seen:
                seen.add(key)
                rows.append(row)
rows.sort(key=lambda r: (r.get('genome_id',''), r.get('run_tag',''), r.get('stage',''), r.get('artifact',''), r.get('path','')))
tmp = out.with_suffix('.tmp')
with tmp.open('w', newline='') as handle:
    writer = csv.DictWriter(handle, fieldnames=header, delimiter='\\t', lineterminator='\\n')
    writer.writeheader()
    writer.writerows(rows)
tmp.replace(out)
PY
  """
}

// --------------------------------------------
// Workflow wiring
// --------------------------------------------
workflow READ_QC {
  main:
    if(cleanString(params.entry_genome_id)) {
      requireGenomeIdInTsv(GENOMESHEET_FILE, 'genome_id', cleanString(params.entry_genome_id), 'READ_QC')
    }
    READ_QC_RUN(GENOME_READS)

  emit:
    qc_dir = READ_QC_RUN.out.qc_dir
    report_inputs = READ_QC_RUN.out.qc_dir.map { meta, qcdir -> qcdir }
}

workflow ASSEMBLY_QC_FROM_GENOME {
  take:
    genome_ch
    reads_ch

  main:
    def assembly_qc_report_inputs_ch = Channel.empty()
    def racon_round_manifest_ch = Channel.empty()
    def evidence_manifest_ch = Channel.empty()

    ASSEMBLY_QC_RUN(genome_ch)
    assembly_qc_report_inputs_ch = assembly_qc_report_inputs_ch.mix(ASSEMBLY_QC_RUN.out.qc_out.map { meta, qcdir -> qcdir })
    evidence_manifest_ch = evidence_manifest_ch.mix(ASSEMBLY_QC_RUN.out.evidence_files.map { meta, files ->
      def evidenceFiles = files instanceof List ? files : [files]
      def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
      tuple(meta, manifest)
    })

    if(params.run_mapping_qc) {
      FINAL_READ_MAPPING_QC(genome_ch.join(reads_ch, by:0))
      assembly_qc_report_inputs_ch = assembly_qc_report_inputs_ch.mix(FINAL_READ_MAPPING_QC.out.mapping_qc.map { meta, qcdir -> qcdir })
      evidence_manifest_ch = evidence_manifest_ch.mix(FINAL_READ_MAPPING_QC.out.evidence_files.map { meta, files ->
        def evidenceFiles = files instanceof List ? files : [files]
        def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
        tuple(meta, manifest)
      })
    }

    if(params.retain_assembly_evidence) {
      ASSEMBLY_EVIDENCE_MANIFEST(evidence_manifest_ch.groupTuple(by: 0))
    }

  emit:
    report_inputs = assembly_qc_report_inputs_ch
}

workflow ASSEMBLY_QC {
  main:
    def genome_ch = assemblyHandoffGenomeChannel('ASSEMBLY_QC')
    if(params.run_mapping_qc) {
      if(cleanString(params.entry_genome_id)) {
        requireGenomeIdInTsv(GENOMESHEET_FILE, 'genome_id', cleanString(params.entry_genome_id), 'ASSEMBLY_QC')
      }
    }
    ASSEMBLY_QC_FROM_GENOME(genome_ch, GENOME_READS)

  emit:
    report_inputs = ASSEMBLY_QC_FROM_GENOME.out.report_inputs
}

workflow ASSEMBLY {
  main:
    if(!params.run_assembly) die("ENTRY ASSEMBLY requires --run_assembly true")
    if(cleanString(params.entry_genome_id)) {
      requireGenomeIdInTsv(GENOMESHEET_FILE, 'genome_id', cleanString(params.entry_genome_id), 'ASSEMBLY')
    }

    def assembly_report_inputs_ch = Channel.empty()
    def racon_round_manifest_ch = Channel.empty()

    if(params.run_read_qc) {
      READ_QC()
      assembly_report_inputs_ch = assembly_report_inputs_ch.mix(READ_QC.out.report_inputs)
    }

    ASSEMBLE_FLYE(GENOME_READS)
    def asm_ch = ASSEMBLE_FLYE.out.contigs
    def assembly_stage_ch = ASSEMBLE_FLYE.out.contigs.map { meta, asm -> tuple(meta, 'flye', asm) }
    def assembly_output_stage_ch = ASSEMBLE_FLYE.out.contigs.map { meta, asm -> tuple(meta, 'flye', asm, false) }
    def assembly_evidence_manifest_ch = ASSEMBLE_FLYE.out.evidence_files.map { meta, files ->
      def evidenceFiles = files instanceof List ? files : [files]
      def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
      tuple(meta, manifest)
    }

    if(params.run_purge_dups) {
      PURGE_DUPS_SELF(asm_ch.join(GENOME_READS, by:0))
      assembly_stage_ch = assembly_stage_ch.mix(PURGE_DUPS_SELF.out.purged.map { meta, asm -> tuple(meta, 'purged', asm) })
      assembly_output_stage_ch = assembly_output_stage_ch.mix(PURGE_DUPS_SELF.out.purged.map { meta, asm -> tuple(meta, 'purged', asm, false) })
      assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(PURGE_DUPS_SELF.out.evidence_files.map { meta, files ->
        def evidenceFiles = files instanceof List ? files : [files]
        def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
        tuple(meta, manifest)
      })
      asm_ch = PURGE_DUPS_SELF.out.purged
    }

    if(params.run_polish && EFFECTIVE_POLISH_STRATEGY != 'none') {
      if(EFFECTIVE_POLISH_STRATEGY in ['racon_medaka', 'racon_only']) {
        POLISH_RACON(asm_ch.join(GENOME_READS, by:0))
        assembly_stage_ch = assembly_stage_ch.mix(POLISH_RACON.out.racon_asm.map { meta, asm -> tuple(meta, 'racon', asm) })
        assembly_output_stage_ch = assembly_output_stage_ch.mix(POLISH_RACON.out.racon_asm.map { meta, asm -> tuple(meta, 'racon', asm, false) })
        racon_round_manifest_ch = racon_round_manifest_ch.mix(POLISH_RACON.out.round_manifest_fragment)
        assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(POLISH_RACON.out.evidence_files.map { meta, files ->
          def evidenceFiles = files instanceof List ? files : [files]
          def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
          tuple(meta, manifest)
        })
        asm_ch = POLISH_RACON.out.racon_asm
      }

      if(EFFECTIVE_POLISH_STRATEGY in ['racon_medaka', 'medaka_only']) {
        POLISH_MEDAKA(asm_ch.join(GENOME_READS, by:0))
        assembly_stage_ch = assembly_stage_ch.mix(POLISH_MEDAKA.out.polished.map { meta, asm -> tuple(meta, 'medaka', asm) })
        assembly_output_stage_ch = assembly_output_stage_ch.mix(POLISH_MEDAKA.out.polished.map { meta, asm -> tuple(meta, 'medaka', asm, false) })
        assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(POLISH_MEDAKA.out.evidence_files.map { meta, files ->
          def evidenceFiles = files instanceof List ? files : [files]
          def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
          tuple(meta, manifest)
        })
        asm_ch = POLISH_MEDAKA.out.polished
      }
    }

    if(params.run_qc) {
      ASSEMBLY_QC_RUN(asm_ch)
      assembly_report_inputs_ch = assembly_report_inputs_ch.mix(ASSEMBLY_QC_RUN.out.qc_out.map { meta, qcdir -> qcdir })
      assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(ASSEMBLY_QC_RUN.out.evidence_files.map { meta, files ->
        def evidenceFiles = files instanceof List ? files : [files]
        def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
        tuple(meta, manifest)
      })

      if(params.run_assembly_stage_qc) {
        ASSEMBLY_STAGE_QC(assembly_stage_ch)
        assembly_report_inputs_ch = assembly_report_inputs_ch.mix(ASSEMBLY_STAGE_QC.out.stage_qc.map { meta, stage, qcdir -> qcdir })
      }

      if(params.run_mapping_qc) {
        FINAL_READ_MAPPING_QC(asm_ch.join(GENOME_READS, by:0))
        assembly_report_inputs_ch = assembly_report_inputs_ch.mix(FINAL_READ_MAPPING_QC.out.mapping_qc.map { meta, qcdir -> qcdir })
        assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(FINAL_READ_MAPPING_QC.out.evidence_files.map { meta, files ->
          def evidenceFiles = files instanceof List ? files : [files]
          def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
          tuple(meta, manifest)
        })
      }
    }

    if(params.retain_assembly_evidence) {
      ASSEMBLY_EVIDENCE_MANIFEST(assembly_evidence_manifest_ch.groupTuple(by: 0))
    }

    if(params.run_hifiasm_ont) {
      HIFIASM_ONT_ASSEMBLE(GENOME_READS)
      assembly_output_stage_ch = assembly_output_stage_ch.mix(HIFIASM_ONT_ASSEMBLE.out.primary_fasta.map { meta, asm -> tuple(meta, 'hifiasm_primary', asm, false) })
      assembly_evidence_manifest_ch = assembly_evidence_manifest_ch.mix(HIFIASM_ONT_ASSEMBLE.out.evidence_files.map { meta, files ->
        def evidenceFiles = files instanceof List ? files : [files]
        def manifest = evidenceFiles.find { it.name.endsWith('.artifacts.tsv') }
        tuple(meta, manifest)
      })

      def hifiasm_stage_ch = HIFIASM_ONT_ASSEMBLE.out.primary_fasta.map { meta, asm ->
        tuple(meta, 'hifiasm_primary', asm)
      }

      if(params.run_qc && params.run_assembly_stage_qc) {
        ASSEMBLY_STAGE_QC_HIFIASM(hifiasm_stage_ch)
        assembly_report_inputs_ch = assembly_report_inputs_ch.mix(ASSEMBLY_STAGE_QC_HIFIASM.out.stage_qc.map { meta, stage, qcdir -> qcdir })
      }

      if(params.run_qc && params.run_mapping_qc) {
        FINAL_READ_MAPPING_QC_HIFIASM(HIFIASM_ONT_ASSEMBLE.out.primary_fasta.join(GENOME_READS, by:0))
        assembly_report_inputs_ch = assembly_report_inputs_ch.mix(FINAL_READ_MAPPING_QC_HIFIASM.out.mapping_qc.map { meta, qcdir -> qcdir })
      }

      if(params.run_qc && params.run_assembly_stage_qc && params.run_mapping_qc) {
        def comparison_ready = ASSEMBLY_QC_RUN.out.qc_out
          .join(FINAL_READ_MAPPING_QC.out.mapping_qc, by:0)
          .join(ASSEMBLY_STAGE_QC_HIFIASM.out.stage_qc.map { meta, stage, qcdir -> tuple(meta, qcdir) }, by:0)
          .join(FINAL_READ_MAPPING_QC_HIFIASM.out.mapping_qc, by:0)
          .map { meta, flye_qc, flye_mapping_qc, hifiasm_qc, hifiasm_mapping_qc ->
            tuple(meta, flye_qc, flye_mapping_qc, hifiasm_qc, hifiasm_mapping_qc)
        }
        ASSEMBLY_CANDIDATE_COMPARISON(comparison_ready)
        assembly_report_inputs_ch = assembly_report_inputs_ch.mix(ASSEMBLY_CANDIDATE_COMPARISON.out.comparison.map { meta, comparison -> comparison })
      }
    }

    ASSEMBLY_OUTPUT_FRAGMENT(assembly_output_stage_ch.mix(asm_ch.map { meta, asm -> tuple(meta, 'final_assembly', asm, true) }))
    MERGE_ASSEMBLY_OUTPUTS(ASSEMBLY_OUTPUT_FRAGMENT.out.fragment.mix(racon_round_manifest_ch).collect())

  emit:
    final_genome = asm_ch
    report_inputs = assembly_report_inputs_ch
}

workflow REPEAT_ANNOTATION_FROM_GENOME {
  take:
    final_genome_ch

  main:
    EDTA_REPEAT(final_genome_ch)
    REPEATMASKER_CUSTOM(final_genome_ch.join(EDTA_REPEAT.out.edta_dir.map { meta, edta_dir, edta_manifest -> tuple(meta, edta_dir) }, by:0))

    def masked_genome_ch = REPEATMASKER_CUSTOM.out.masked_out.map { meta, repeat_dir ->
      def masked = file("${repeat_dir}/${meta.id}.softmasked.fa")
      if(masked.exists()) {
        tuple(meta, masked)
      } else {
        def fall = file("${repeat_dir}/${meta.id}.fa")
        tuple(meta, fall)
      }
    }

    REPEAT_OUTPUT_FRAGMENT(REPEATMASKER_CUSTOM.out.masked_out)
    MERGE_REPEAT_OUTPUTS(REPEAT_OUTPUT_FRAGMENT.out.fragment.collect())

  emit:
    masked_genome = masked_genome_ch
    report_inputs = REPEATMASKER_CUSTOM.out.masked_out.map { meta, repeatdir -> repeatdir }
}

workflow REPEAT_ANNOTATION {
  main:
    def final_genome_ch = assemblyHandoffGenomeChannel('REPEAT_ANNOTATION')
    REPEAT_ANNOTATION_FROM_GENOME(final_genome_ch)

  emit:
    masked_genome = REPEAT_ANNOTATION_FROM_GENOME.out.masked_genome
    report_inputs = REPEAT_ANNOTATION_FROM_GENOME.out.report_inputs
}

workflow STRUCTURAL_ANNOTATION_FROM_GENOME {
  take:
    masked_genome_ch

  main:
    def genome_for_anno = masked_genome_ch.map { gmeta, genome_fa -> tuple(gmeta.id, gmeta, genome_fa) }
    def evidence_files_ch = Channel.empty()
    def rna_bams_for_braker_ch = Channel.empty()

    if(params.run_isoseq_evidence) {
      def isoseq_ready = ANNO_META
        .filter { gid, ameta -> ameta.run_annotation && ameta.evidence_type == 'isoseq' }
        .join(genome_for_anno, by:0)
        .map { gid, ameta, gmeta, genome_fa ->
          if(!ameta.transcripts_fa || ameta.transcripts_fa == '.') die("Iso-Seq row missing transcripts_fasta for ${gid}:${ameta.sample_id}")
          def tx = file(ameta.transcripts_fa)
          if(!tx.exists()) die("Missing transcripts_fasta for ${gid}:${ameta.sample_id} -> ${ameta.transcripts_fa}")
          tuple(gmeta, ameta, genome_fa, tx)
        }

      ISOSEQ_MAP_TRANSCRIPTS(isoseq_ready)
      ISOSEQ_STRINGTIE_SAMPLE(ISOSEQ_MAP_TRANSCRIPTS.out.mapped_bam)

      def isoseq_merge_ready = ISOSEQ_STRINGTIE_SAMPLE.out.sample_gtf
        .map { gmeta, ameta, gtf -> tuple(gmeta.id, gmeta, gtf) }
        .groupTuple(by: 0)
        .join(genome_for_anno, by:0)
        .map { gid, gmetas, gtfs, gmeta2, genome_fa ->
          tuple(gmetas[0], gtfs, genome_fa)
        }

      ISOSEQ_MERGE_STRINGTIE(isoseq_merge_ready)
      evidence_files_ch = evidence_files_ch.mix(
        ISOSEQ_MERGE_STRINGTIE.out.merged_gtf.map { gmeta, merged_gtf, txfa -> tuple(gmeta.id, gmeta, merged_gtf) }
      )
      evidence_files_ch = evidence_files_ch.mix(
        ISOSEQ_MERGE_STRINGTIE.out.merged_gtf.map { gmeta, merged_gtf, txfa -> tuple(gmeta.id, gmeta, txfa) }
      )
    }

    if(params.run_rnaseq_evidence) {
      def rnaseq_ready = ANNO_META
        .filter { gid, ameta -> ameta.run_annotation && (ameta.evidence_type in ['rnaseq_short','rnaseq','short_rna','short-read-rna']) }
        .join(genome_for_anno, by:0)
        .map { gid, ameta, gmeta, genome_fa ->
          if(!ameta.rnaseq_r1 || ameta.rnaseq_r1 == '.') die("RNA-seq row missing rnaseq_r1 for ${gid}:${ameta.sample_id}")
          def r1 = readListFromGlob(ameta.rnaseq_r1, true)
          def r2 = []
          if(ameta.read_layout != 'single') {
            if(!ameta.rnaseq_r2 || ameta.rnaseq_r2 == '.') die("Paired RNA-seq row missing rnaseq_r2 for ${gid}:${ameta.sample_id}")
            r2 = readListFromGlob(ameta.rnaseq_r2, true)
          }
          tuple(gmeta, ameta, genome_fa, r1, r2)
        }

      RNASEQ_QC(rnaseq_ready.map { gmeta, ameta, genome_fa, r1, r2 -> tuple(gmeta, ameta, r1, r2) })

      def rnaseq_genomes_for_star = rnaseq_ready
        .map { gmeta, ameta, genome_fa, r1, r2 -> tuple(gmeta.id, gmeta, genome_fa) }
        .groupTuple(by:0)
        .map { gid, gmetas, genome_fas -> tuple(gmetas[0], genome_fas[0]) }

      STAR_INDEX(rnaseq_genomes_for_star)

      def star_ready = rnaseq_ready
        .map { gmeta, ameta, genome_fa, r1, r2 -> tuple(gmeta.id, gmeta, ameta, r1, r2) }
        .join(STAR_INDEX.out.star_index.map { gmeta, idx -> tuple(gmeta.id, idx) }, by:0)
        .map { gid, gmeta, ameta, r1, r2, idx -> tuple(gmeta, ameta, idx, r1, r2) }

      STAR_ALIGN_RNASEQ(star_ready)
      RNASEQ_STRINGTIE_SAMPLE(STAR_ALIGN_RNASEQ.out.aligned_bam)

      def rnaseq_merge_ready = RNASEQ_STRINGTIE_SAMPLE.out.sample_gtf
        .map { gmeta, ameta, gtf -> tuple(gmeta.id, gmeta, gtf) }
        .groupTuple(by: 0)
        .join(genome_for_anno, by:0)
        .map { gid, gmetas, gtfs, gmeta2, genome_fa ->
          tuple(gmetas[0], gtfs, genome_fa)
        }

      RNASEQ_MERGE_STRINGTIE(rnaseq_merge_ready)
      evidence_files_ch = evidence_files_ch.mix(
        RNASEQ_MERGE_STRINGTIE.out.merged_gtf.map { gmeta, merged_gtf, txfa -> tuple(gmeta.id, gmeta, merged_gtf) }
      )
      evidence_files_ch = evidence_files_ch.mix(
        RNASEQ_MERGE_STRINGTIE.out.merged_gtf.map { gmeta, merged_gtf, txfa -> tuple(gmeta.id, gmeta, txfa) }
      )
      evidence_files_ch = evidence_files_ch.mix(
        STAR_ALIGN_RNASEQ.out.aligned_bam.map { gmeta, ameta, bam, bai, logf -> tuple(gmeta.id, gmeta, logf) }
      )

      rna_bams_for_braker_ch = STAR_ALIGN_RNASEQ.out.aligned_bam
        .map { gmeta, ameta, bam, bai, logf -> tuple(gmeta.id, gmeta, bam) }
        .groupTuple(by:0)
        .map { gid, gmetas, bams -> tuple(gid, gmetas[0], bams) }
    }

    if(params.run_protein_evidence) {
      def proteins_ready = ANNO_META
        .filter { gid, ameta -> ameta.run_annotation && ameta.evidence_type == 'protein' }
        .join(genome_for_anno, by:0)
        .map { gid, ameta, gmeta, genome_fa ->
          if(!ameta.proteins_faa || ameta.proteins_faa == '.') die("Protein evidence row missing proteins_faa for ${gid}:${ameta.sample_id}")
          def prots = readListFromGlob(ameta.proteins_faa, true)
          tuple(gid, gmeta, genome_fa, prots)
        }
        .groupTuple(by:0)
        .map { gid, gmetas, genome_fas, protein_lists ->
          tuple(gmetas[0], genome_fas[0], protein_lists.flatten())
        }

      MINIPROT_ALIGN_PROTEINS(proteins_ready)
      evidence_files_ch = evidence_files_ch.mix(
        MINIPROT_ALIGN_PROTEINS.out.protein_gff.map { gmeta, gff, paf -> tuple(gmeta.id, gmeta, gff) }
      )
      evidence_files_ch = evidence_files_ch.mix(
        MINIPROT_ALIGN_PROTEINS.out.protein_gff.map { gmeta, gff, paf -> tuple(gmeta.id, gmeta, paf) }
      )
    }

    masked_genome_ch
        .map { gmeta, genome_fa -> tuple(gmeta.id, genome_fa) }
        .view { "DEBUG masked_genome_for+braker -> ${it}" }

    rna_bams_for_braker_ch
        .view { "DEBUG rna_bams_for_braker_ch -> ${it}" }

    if(params.run_braker3) {
      def braker_ready = rna_bams_for_braker_ch
        .join(masked_genome_ch.map { gmeta, genome_fa -> tuple(gmeta.id, genome_fa) }, by:0)
        .map { gid, gmeta, bams, genome_fa -> tuple(gmeta, genome_fa, bams) }
        .view { "DEBUG braker_ready -> ${it}" }

      BRAKER3_RUN(braker_ready)
      evidence_files_ch = evidence_files_ch.mix(
        BRAKER3_RUN.out.braker_dir.map { gmeta, braker_dir -> tuple(gmeta.id, gmeta, braker_dir) }
      )
      STRUCTURAL_OUTPUT_FRAGMENT(BRAKER3_RUN.out.braker_dir)
      MERGE_STRUCTURAL_OUTPUTS(STRUCTURAL_OUTPUT_FRAGMENT.out.fragment.collect())
    }

    def bundle_ready = evidence_files_ch
      .groupTuple(by: 0)
      .join(masked_genome_ch.map { gmeta, genome_fa -> tuple(gmeta.id, genome_fa) }, by:0)
      .map { gid, gmetas, evidence_files, genome_fa ->
        tuple(gmetas[0], genome_fa, evidence_files)
      }

    ANNOTATION_BUNDLE(bundle_ready)
}

workflow STRUCTURAL_ANNOTATION {
  main:
    def masked_genome_ch = repeatHandoffGenomeChannel('STRUCTURAL_ANNOTATION')
    if(cleanString(params.entry_genome_id)) {
      requireGenomeIdInTsv(ANNOTATIONSHEET_FILE, 'genome_id', cleanString(params.entry_genome_id), 'STRUCTURAL_ANNOTATION')
    }
    STRUCTURAL_ANNOTATION_FROM_GENOME(masked_genome_ch)
}

workflow FUNCTIONAL_ANNOTATION {
  main:
    def useStructuralHandoff = cleanString(params.entry_gff3) ||
      cleanString(params.entry_gtf) ||
      cleanString(params.entry_protein_fasta) ||
      cleanString(params.entry_cds_fasta) ||
      cleanString(params.entry_genome_id) ||
      cleanString(params.entry_run_tag) ||
      cleanString(params.entry_annotation_stage)

    if(!useStructuralHandoff && !FUNCTIONAL_ANNOTATIONSHEET_FILE.exists()) {
      die("ENTRY FUNCTIONAL_ANNOTATION functional_annotationsheet not found: ${params.functional_annotationsheet}")
    }
    if(!params.run_functional_phase1 && !params.run_functional_eggnog && !params.run_functional_phase3_summary) {
      die("ENTRY FUNCTIONAL_ANNOTATION requires at least one functional phase toggle to be true")
    }
    if(params.run_functional_phase3_summary && params.functional_phase3_require_existing) {
      [
        FUNCTIONAL_PHASE3_COMBINED_ANNOTATIONS_FILE,
        FUNCTIONAL_PHASE3_EGGNOG_SUMMARY_FILE,
        FUNCTIONAL_PHASE3_PHASE2_SUMMARY_FILE,
        FUNCTIONAL_PHASE3_DSX_AUDIT_FILE,
        FUNCTIONAL_PHASE3_PHASE1_SUMMARY_FILE
      ].each { f ->
        if(!f.exists()) die("ENTRY FUNCTIONAL_ANNOTATION Phase 3 required input not found: ${f}")
      }
    }

  def functionalSpeciesInclude = cleanString(params.functional_species_include)
    .split(',')
    .collect { it.trim() }
    .findAll { it }

  def functional_meta_ch = useStructuralHandoff ? structuralFunctionalMetaChannel('FUNCTIONAL_ANNOTATION') : FUNCTIONAL_META

  def functional_fasta_ready_all = functional_meta_ch
    .filter { meta -> isUsableManifestPath(meta.protein_fasta) && isUsableManifestPath(meta.cds_fasta) }
    .map { meta -> tuple(meta, file(meta.protein_fasta), file(meta.cds_fasta)) }

  def functional_fasta_ready_selected = functional_meta_ch
    .filter { meta -> isUsableManifestPath(meta.protein_fasta) && isUsableManifestPath(meta.cds_fasta) }
    .filter { meta -> functionalSpeciesInclude.isEmpty() || functionalSpeciesInclude.contains(meta.species) || functionalSpeciesInclude.contains(meta.assembly_name) }
    .map { meta -> tuple(meta, file(meta.protein_fasta), file(meta.cds_fasta)) }

  def functionalPhase3SpeciesInclude = cleanString(params.functional_phase3_species)
    .split(',')
    .collect { it.trim() }
    .findAll { it }

  def functional_phase3_ready_selected = functional_meta_ch
    .filter { meta ->
      def include = functionalPhase3SpeciesInclude.isEmpty() ? functionalSpeciesInclude : functionalPhase3SpeciesInclude
      include.isEmpty() || include.contains(meta.species) || include.contains(meta.assembly_name)
    }
    .filter { meta ->
      isUsableManifestPath(meta.protein_fasta) &&
      isUsableManifestPath(meta.cds_fasta) &&
      isUsableManifestPath(meta.gff3) &&
      isUsableManifestPath(meta.gtf) &&
      isUsableManifestPath(meta.dsx_genomic_region) &&
      isUsableManifestPath(meta.dsx_protein_fasta) &&
      isUsableManifestPath(meta.dsx_cds_fasta)
    }
    .map { meta ->
      tuple(
        meta,
        file(meta.protein_fasta),
        file(meta.cds_fasta),
        file(meta.gff3),
        file(meta.gtf),
        file(meta.dsx_genomic_region),
        file(meta.dsx_protein_fasta),
        file(meta.dsx_cds_fasta)
      )
    }

  if(params.run_functional_phase1) {
    FUNCTIONAL_MANIFEST_AUDIT(Channel.of(FUNCTIONAL_ANNOTATIONSHEET_FILE))

    FUNCTIONAL_FASTA_STATS(functional_fasta_ready_all)

    FUNCTIONAL_PHASE1_SUMMARY(
      FUNCTIONAL_MANIFEST_AUDIT.out.audit_tsv,
      FUNCTIONAL_MANIFEST_AUDIT.out.missing_paths_tsv,
      FUNCTIONAL_FASTA_STATS.out.stats.map { meta, stats_tsv, protein_ids, cds_ids -> stats_tsv }.collect()
    )
  }

  if(params.run_functional_eggnog) {
    def functional_eggnog_ready = functional_fasta_ready_selected
      .map { meta, protein_fasta, cds_fasta -> tuple(meta, protein_fasta) }

    FUNCTIONAL_EGGNOG_ANNOTATE(functional_eggnog_ready)

    FUNCTIONAL_EGGNOG_SUMMARY(
      FUNCTIONAL_EGGNOG_ANNOTATE.out.eggnog.map { meta, annotations, no_annotations, status -> status }.collect(),
      FUNCTIONAL_EGGNOG_ANNOTATE.out.eggnog.map { meta, annotations, no_annotations, status -> annotations }.collect()
    )

    FUNCTIONAL_DSX_PROPAGATION_AUDIT(
      FUNCTIONAL_EGGNOG_ANNOTATE.out.eggnog.map { meta, annotations, no_annotations, status -> annotations }.collect(),
      FUNCTIONAL_EGGNOG_ANNOTATE.out.eggnog.map { meta, annotations, no_annotations, status -> no_annotations }.collect()
    )

    if(params.run_functional_phase2_summary) {
      FUNCTIONAL_PHASE2_SUMMARY(
        FUNCTIONAL_EGGNOG_SUMMARY.out.summary_tsv,
        FUNCTIONAL_DSX_PROPAGATION_AUDIT.out.audit_tsv
      )
    }
  }

  if(params.run_functional_phase3_summary) {
    FUNCTIONAL_PHASE3_REPORT(
      functional_phase3_ready_selected,
      Channel.value(FUNCTIONAL_PHASE3_COMBINED_ANNOTATIONS_FILE),
      Channel.value(FUNCTIONAL_PHASE3_EGGNOG_SUMMARY_FILE),
      Channel.value(FUNCTIONAL_PHASE3_PHASE2_SUMMARY_FILE),
      Channel.value(FUNCTIONAL_PHASE3_DSX_AUDIT_FILE),
      Channel.value(FUNCTIONAL_PHASE3_PHASE1_SUMMARY_FILE),
      Channel.value(FUNCTIONAL_ANNOTATIONSHEET_FILE)
    )
  }

}

workflow FULL {
  main:
  def full_report_inputs_ch = Channel.empty()

  if(params.run_assembly) {
    ASSEMBLY()
    def final_genome_ch = ASSEMBLY.out.final_genome
    def masked_genome_ch = final_genome_ch
    full_report_inputs_ch = full_report_inputs_ch.mix(ASSEMBLY.out.report_inputs)

    if(params.run_repeat) {
      REPEAT_ANNOTATION_FROM_GENOME(final_genome_ch)
      masked_genome_ch = REPEAT_ANNOTATION_FROM_GENOME.out.masked_genome
      full_report_inputs_ch = full_report_inputs_ch.mix(REPEAT_ANNOTATION_FROM_GENOME.out.report_inputs)
    }

    if(params.run_annotation) {
      STRUCTURAL_ANNOTATION_FROM_GENOME(masked_genome_ch)
    }
  } else {
    log.info("Skipping genome assembly branch because params.run_assembly=false")
  }

  if(params.run_functional_annotation) {
    FUNCTIONAL_ANNOTATION()
  }

  if(params.run_multiqc) {
    MULTIQC_REPORT(full_report_inputs_ch.collect())
  }
}

workflow {
  FULL()
}


// USAGE
// sbatch Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=READ_QC Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=ASSEMBLY Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=ASSEMBLY_QC,ENTRY_GENOME_ID=<genome_id>,ENTRY_GENOME_FASTA=/path/to/final_assembly.fasta Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=REPEAT_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_GENOME_FASTA=/path/to/final_assembly.fasta Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=STRUCTURAL_ANNOTATION,ENTRY_GENOME_ID=<genome_id>,ENTRY_GENOME_FASTA=/path/to/final_softmasked.fa Run_nf_gen-annot.sh
// sbatch --export=ALL,ENTRY=FUNCTIONAL_ANNOTATION,RUN_FUNCTIONAL_PHASE1=true Run_nf_gen-annot.sh

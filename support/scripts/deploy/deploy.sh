#!/bin/bash
# usage: deploy.sh WSnnn
#
# Builds the WormMine input directory (datadir) for one WormBase release: downloads, FASTA/GFF/ontology prep,
# AceDB prep for the classes handled here, then split_deploy/*.sh for the classes it prepares.
#
# Settings (environment variables, all optional):
#   DATADIR         output directory, must not exist or be empty (default /root/data/mine_input/datadir<WSnnn>).
#                   project.xml reads it through the &datadir; entity (see set_scratch_config.sh).
#   REUSE_DATADIR   1 = allow a non-empty DATADIR (resume; files already in place are kept)
#   SOURCEDIR       AceDB XML dumps, <Class>.xml or <Class>.xml.gz (default /root/data/acedb_dumps/<WSnnn>)
#   INTERMINE       WormMine checkout with the support/ directory (default /opt/intermine/wormmine)
#   SEED_DIR        a finished datadir (for example an older build). When a download fails or comes back empty
#                   (downloads.wormbase.org answers 403 on some hosts), the file is taken from SEED_DIR at the same
#                   relative path, as <path> or <path>.gz. Without SEED_DIR a failed download stops the script.
#   FTP_DIR         local copy of the release downloads (the files of downloads.wormbase.org/releases/<WSnnn>/species/*/*
#                   and ONTOLOGY/*, flat, by file name). A file found there is used instead of a download.
#   UNIPROT_TAXA, UNIPROT_RAW, INTERPRO_URL   see uniprot.sh (UniProt and InterPro downloads)
#   SKIP_SPLIT      1 = do not run split_deploy/*.sh at the end (gene, RNAi and the other large classes are prepared there)
#   STREAM_PREP     1 = run the prep chains of the small classes as pipes and write <prepped file>.gz (no unpacked dump on disk;
#                   the source reads .xml.gz). Default 0: plain files, as before.
#   KEEP_RAW        1 = keep the unpacked dumps and intermediate files of the prep chains (default: removed)
#
# Downloads go to a temporary file in the target directory and are moved into place only when they are not empty
# (and, for .gz, when gzip -t passes), so a 403 never leaves an empty file that a later run mistakes for data.

set -uo pipefail

wbrel="${1:?usage: deploy.sh WSnnn}"
echo 'Release version' "$wbrel"

declare -A species=(["c_elegans"]="PRJNA13758"
                    ["b_malayi"]="PRJNA10729"
                    ["c_angaria"]="PRJNA51225"
                    ["c_brenneri"]="PRJNA20035"
                    ["c_briggsae"]="PRJNA10731"
                    ["c_japonica"]="PRJNA12591"
                    ["c_remanei"]="PRJNA53967"
                    ["c_tropicalis"]="PRJNA53597"
                    ["o_volvulus"]="PRJEB513"
                    ["p_pacificus"]="PRJNA12644"
                    ["p_redivivus"]="PRJNA186477"
                    ["s_ratti"]="PRJEB125"
                    ["c_sinica"]="PRJNA194557"
                    ["t_muris"]="PRJEB126")

sourcedir="${SOURCEDIR:-/root/data/acedb_dumps/$wbrel}"
intermine="${INTERMINE:-/opt/intermine/wormmine}"
datadir="${DATADIR:-/root/data/mine_input/datadir$wbrel}"
seeddir="${SEED_DIR:-}"
ftpdir="${FTP_DIR:-}"
acexmldir="$datadir/wormbase-acedb"
testlab="$intermine/support/scripts"
mappings="$intermine/support/properties_xpath"
base="https://downloads.wormbase.org/releases/$wbrel"

die() { echo "ERROR: $*" >&2; exit 1; }

[ -d "$sourcedir" ] || die "dump directory $sourcedir not found"
[ -d "$intermine/support" ] || die "WormMine code not found at $intermine"
case "$datadir" in /|"") die "DATADIR is empty or /";; esac
if [ -n "$(ls -A "$datadir" 2>/dev/null)" ] && [ "${REUSE_DATADIR:-0}" != 1 ]; then
  die "$datadir is not empty; use a fresh directory (or REUSE_DATADIR=1 to resume)"
fi
mkdir -p "$datadir" || die "cannot create $datadir"

echo 'Dumps    ' "$sourcedir"
echo 'Datadir  ' "$datadir"
echo 'Code     ' "$intermine"
echo 'Seed     ' "${seeddir:-none}"
echo

# fetch <url> <dest> [gz] : download to <dest>. With "gz" the URL is a gzip file and <dest> gets the decompressed
# text. Falls back to SEED_DIR/<dest relative to datadir>[.gz]. Returns 1 when neither source gives a non-empty file.
fetch() {
  local url="$1" dest="$2" mode="${3:-}" tmp rel cand
  mkdir -p "$(dirname "$dest")"
  tmp="$(mktemp "$dest.part.XXXXXX")" || return 1
  local local_copy=""
  if [ -n "$ftpdir" ]; then
    for cand in "$ftpdir/$(basename "$url")" "$ftpdir/$(basename "$url").gz"; do [ -s "$cand" ] && local_copy="$cand" && break; done
  fi
  if [ -n "$local_copy" ]; then
    echo "using local copy $local_copy" >&2
    case "$local_copy" in
      *.gz) if gzip -t "$local_copy" 2>/dev/null; then gzip -dc "$local_copy" > "$tmp"; else : > "$tmp"; fi ;;
      *) cp "$local_copy" "$tmp" ;;
    esac
  elif wget -q -O "$tmp" "$url" && [ -s "$tmp" ]; then
    if [ "$mode" = gz ]; then
      if gzip -t "$tmp" 2>/dev/null && gzip -dc "$tmp" > "$tmp.txt" && [ -s "$tmp.txt" ]; then
        mv "$tmp.txt" "$tmp"
      else
        rm -f "$tmp.txt"; : > "$tmp"
      fi
    fi
  else
    : > "$tmp"
  fi
  if [ ! -s "$tmp" ] && [ -n "$seeddir" ]; then
    rel="${dest#"$datadir"/}"
    for cand in "$seeddir/$rel" "$seeddir/$rel.gz"; do
      if [ -s "$cand" ]; then
        echo "download failed, using seed $cand" >&2
        case "$cand" in *.gz) gzip -dc "$cand" > "$tmp";; *) cp "$cand" "$tmp";; esac
        break
      fi
    done
  fi
  if [ -s "$tmp" ]; then
    mv "$tmp" "$dest"
  else
    rm -f "$tmp"
    echo "ERROR: could not get $url" >&2
    return 1
  fi
}

# dump_to <Class> <dest> : the AceDB dump as text in <dest>, whether it is stored as .xml or .xml.gz
dump_to() {
  local src="$sourcedir/$1.xml"
  if [ -s "$src.gz" ]; then gzip -dc "$src.gz" > "$2"
  elif [ -s "$src" ]; then cp "$src" "$2"
  else echo "ERROR: dump $src(.gz) missing or empty" >&2; return 1; fi
  [ -s "$2" ] || { echo "ERROR: $2 is empty" >&2; return 1; }
}

# put_mapping <dir> <file> : copy a mapping file from support/properties_xpath, always (the prepped file may exist)
put_mapping() {
  mkdir -p "$acexmldir/$1/mapping"
  [ -s "$mappings/$2" ] || die "mapping $mappings/$2 not found"
  cp -v "$mappings/$2" "$acexmldir/$1/mapping/"
}

################### FTP ########################
################## Species ####################
for spe in "${!species[@]}"
do
  prj="${species["$spe"]}"
  # only the species whose proteins project.xml loads (the others would be downloaded for nothing)
  if ! grep -q "fasta/$spe/proteins/prepped" "$intermine/project.xml"; then
    echo "species $spe: no protein source in project.xml, skipped"; continue
  fi
  echo species: "$spe" "$prj"

  #################### get the protein data ####################
  echo 'Getting protein data'
  mkdir -vp "$datadir/fasta/$spe/proteins/raw" "$datadir/fasta/$spe/proteins/prepped"
  raw="$datadir/fasta/$spe/proteins/raw/$spe.$prj.$wbrel.protein.fa"
  if [ ! -s "$raw" ]; then
    echo 'transferring' "$spe.$prj.$wbrel.protein.fa.gz"
    fetch "$base/species/$spe/$prj/$spe.$prj.$wbrel.protein.fa.gz" "$raw" gz || die "protein FASTA for $spe"
  else
    echo "$raw found, not transferring"
  fi
  echo 'Pre-processing protein FASTA file'
  awk '{ if (NF > 1) {split($2,res,"="); print ">"res[2]} else {print}}' < "$raw" > "$datadir/fasta/$spe/proteins/prepped/$spe.$prj.$wbrel.protein.final.fa" || die "protein prep for $spe"
  echo
done

spe=c_elegans
prj="${species[$spe]}"
echo species: "$spe" "$prj"

# loaded() : true when project.xml reads the directory <$1> of the datadir (sources that are not loaded are not prepared)
# XML comments are stripped first: a commented-out source (homologene, ensembl-compara) does not count as loaded.
loaded() { local p; p="$(perl -0pe 's/<!--.*?-->//gs' "$intermine/project.xml")"; grep -q "$1" <<< "$p"; }

#################### get the genomic data ####################
echo 'Getting genomic data'
mkdir -vp "$datadir/fasta/$spe/genomic"
f="$datadir/fasta/$spe/genomic/$spe.$prj.$wbrel.genomic.fa"
if ! loaded "fasta/$spe/genomic"; then
  echo "no genomic FASTA source in project.xml, skipped"
elif [ ! -s "$f" ]; then
  fetch "$base/species/$spe/$prj/$spe.$prj.$wbrel.genomic.fa.gz" "$f" gz || die "genomic FASTA"
else
  echo "$f found, not transferring"
fi
echo

for kind in mRNA CDS
do
  case "$kind" in
    mRNA) loaded "fasta/$spe/transcript" || { echo "no transcript FASTA source in project.xml, skipped"; continue; } ;;
    CDS)  loaded "fasta/$spe/cds" || { echo "no CDS FASTA source in project.xml, skipped"; continue; } ;;
  esac
  case "$kind" in
    mRNA) label=Transcript; dir=transcript; prefix='Transcript:' ;;
    CDS)  label=CDS;        dir=cds;        prefix='CDS:' ;;
  esac
  echo "Getting $label FASTA"
  mkdir -vp "$datadir/fasta/$spe/$dir/raw" "$datadir/fasta/$spe/$dir/final"
  raw="$datadir/fasta/$spe/$dir/raw/$spe.$prj.$wbrel.${kind}_transcripts.fa"
  if [ ! -s "$raw" ]; then
    fetch "$base/species/$spe/$prj/$spe.$prj.$wbrel.${kind}_transcripts.fa.gz" "$raw" gz || die "$label FASTA"
  else
    echo "$raw found, not transferring"
  fi
  echo "Pre-processing $label FASTA file"
  sed "s/>/>$prefix/g" "$raw" | sed 's/gene=.*//g' > "$datadir/fasta/$spe/$dir/final/$spe.$prj.$wbrel.${kind}_transcripts.prepped.fa" || die "$label FASTA prep"
  echo
done

#################### get gff annotations ####################
echo 'Getting gff data'
mkdir -vp "$datadir/wormbase-gff3/raw" "$datadir/wormbase-gff3/final" "$datadir/wormbase-gff3/mapping"
cp -v "$mappings/id_mapping.tab" "$datadir/wormbase-gff3/mapping/" || die "id_mapping.tab"
if ! loaded "wormbase-gff3/final"; then
  echo "no GFF3 source in project.xml, skipped"
else
  gff="$datadir/wormbase-gff3/raw/$spe.$prj.$wbrel.gff"
  if [ ! -s "$gff" ]; then
    echo 'transferring' "$spe.$prj.$wbrel.gff"
    fetch "$base/species/$spe/$prj/$spe.$prj.$wbrel.annotations.gff3.gz" "$gff" gz || die "GFF3"
  else
    echo "$gff found"
  fi
  if [ -z "$(ls -A "$datadir/wormbase-gff3/final" 2>/dev/null)" ]; then
    echo 'Starting GFF3 pre-processing'
    bash "$testlab/gff3/scrape_gff3.sh" "$gff" "$datadir/wormbase-gff3/final/$spe.$prj.$wbrel.gff" || die "scrape_gff3"
    (cd "$datadir/wormbase-gff3/final" && python3 "$testlab/gff3/exon_processing.py" "$spe.$prj.$wbrel.gff" && rm "$spe.$prj.$wbrel.gff") || die "exon_processing"
    echo 'Done #########################'
  fi
fi
echo


#################### gene ontology ####################
if [ ! -s "$datadir/go/gene_ontology.1_2.obo" ];then
  echo 'Transferring gene ontology file'
  fetch "$base/ONTOLOGY/gene_ontology.$wbrel.obo" "$datadir/go/gene_ontology.1_2.obo" || die "gene ontology"
else
  echo 'gene ontolgy file found'
fi
echo

#################### anatomy ontology #################
if [ ! -s "$datadir/ontology/anatomy_ontology.obo" ];then
  echo 'Transferring anatomy ontology file'
  fetch "$base/ONTOLOGY/anatomy_ontology.$wbrel.obo" "$datadir/ontology/anatomy_ontology.obo" || die "anatomy ontology"
  sed -i '/subset:/d' "$datadir/ontology/anatomy_ontology.obo"
else
  echo 'anatomy ontolgy file found'
fi
echo

#################### disease ontology #################
if [ ! -s "$datadir/ontology/disease_ontology.obo" ];then
  echo 'Transferring disease ontology file'
  fetch "$base/ONTOLOGY/disease_ontology.$wbrel.obo" "$datadir/ontology/disease_ontology.obo" || die "disease ontology"
else
  echo 'disease ontolgy file found'
fi
echo

#################### sequence ontology #################
# project.xml loads the SOTerm items from so.obo (source "so"). The package decision used the Alliance so.obo
# (data-version 2026-08-07, 2,409 terms: all 1,822 AceDB SO ids and all 60 Gene.biotype ids); put that file here
# beforehand, or the current release of the Sequence Ontology is downloaded.
if [ ! -s "$datadir/ontology/so.obo" ];then
  echo 'Transferring sequence ontology file'
  fetch "https://raw.githubusercontent.com/The-Sequence-Ontology/SO-Ontologies/master/Ontology_Files/so.obo" "$datadir/ontology/so.obo" || die "so.obo"
else
  echo 'sequence ontology file found'
fi
echo

#################### phenotype ontology ################
if [ ! -s "$datadir/ontology/phenotype_ontology.obo" ];then
  echo 'Transferring phenotype ontology file'
  fetch "$base/ONTOLOGY/phenotype_ontology.$wbrel.obo" "$datadir/ontology/phenotype_ontology.obo" || die "phenotype ontology"
else
  echo 'phenotype ontolgy file found'
fi
echo


#################### gene association #################
mkdir -vp "$datadir/go-annotation/raw" "$datadir/go-annotation/final"
if [ ! -s "$datadir/go-annotation/final/gene_association_sorted_filtered.wb" ];then
  echo 'Transferring gene association file'
  fetch "$base/ONTOLOGY/gene_association.$wbrel.wb" "$datadir/go-annotation/raw/gene_association.$wbrel.wb" || die "gene association"
  echo 'Sorting'
  sort -k 2,2 "$datadir/go-annotation/raw/gene_association.$wbrel.wb" > "$datadir/go-annotation/raw/gene_association_sorted.wb" || die "sort"
  echo 'Filtering'
  bash "$testlab/go-annotation/filter_out_uniprot.sh" "$datadir/go-annotation/raw/gene_association_sorted.wb" "$datadir/go-annotation/final/gene_association_sorted_filtered.wb" || die "filter_out_uniprot"
else
  echo 'gene association file found'
fi
echo

################### AceDB processing #################
# From WS298 the classes below are prepared by split_deploy/*.sh (gene.sh first, then paper, laboratory,
# interaction, strain, transgene, construct, disease_model_annotation, operon, gene_class, expression_pattern,
# expression_cluster, transcript, variation, cds, protein, rearrangement, antibody, person, homology_group, feature). Those scripts use wb-acedb/prep_acedb_text.pl (inline
# markup and entities stay inside the text values) and remove references to genes the Gene source does not load
# (wb-acedb/prep_gene_ids.py, filter_gene_refs.py). The blocks below prepare the other classes.
######################################################

# stream_dump <Class> : the dump on stdout; chain_stream <perl script>... : the scripts as one pipe (stdin to stdout)
stream_dump() {
  if [ -s "$sourcedir/$1.xml.gz" ]; then gzip -dc "$sourcedir/$1.xml.gz"
  elif [ -s "$sourcedir/$1.xml" ]; then cat "$sourcedir/$1.xml"
  else echo "ERROR: dump $sourcedir/$1.xml(.gz) missing or empty" >&2; return 1; fi
}
chain_stream() {
  local s="$1"; shift
  if [ "$#" -eq 0 ]; then perl "$testlab/wb-acedb/$s" /dev/stdin /dev/stdout
  else perl "$testlab/wb-acedb/$s" /dev/stdin /dev/stdout | chain_stream "$@"; fi
}

# prep_chain <name> <Class> <dir> <mapping> <prepped file> <perl script>... : dump, mapping, perl prep chain.
# Every perl script but the last writes <dir>/<Class>.step<N>.xml; the last writes <dir>/<prepped file>.part,
# moved to <dir>/XML/<prepped file> when it is not empty.
prep_chain() {
  local name="$1" class="$2" dir="$3" mapping="$4" out="$5"; shift 5
  local in="$acexmldir/$dir/$class.xml" step=0 target script
  echo "$name"
  mkdir -vp "$acexmldir/$dir/XML"
  put_mapping "$dir" "$mapping"
  if [ -s "$acexmldir/$dir/XML/$out" ] || [ -s "$acexmldir/$dir/XML/$out.gz" ]; then echo "$name file processed"; echo; return 0; fi
  if [ "${STREAM_PREP:-0}" = 1 ]; then
    local dst="$acexmldir/$dir/XML/$out.gz"
    ( stream_dump "$class" | chain_stream "$@" | gzip -c > "$dst.part" ) || die "$name prep chain"
    [ -s "$dst.part" ] && [ "$(gzip -dc "$dst.part" | head -c 100 | wc -c)" -gt 0 ] || die "$name prep wrote an empty file"
    mv "$dst.part" "$dst"
    echo; return 0
  fi
  dump_to "$class" "$in" || die "dump $class"
  for script in "$@"; do
    step=$((step + 1))
    if [ "$step" -eq "$#" ]; then target="$acexmldir/$dir/$out.part"; else target="$acexmldir/$dir/$class.step$step.xml"; fi
    perl "$testlab/wb-acedb/$script" "$in" "$target" || die "$script"
    in="$target"
  done
  [ -s "$in" ] || die "$name prep wrote an empty file"
  mv "$in" "$acexmldir/$dir/XML/$out"
  # the unpacked dump and the intermediate files are large; KEEP_RAW=1 keeps them
  if [ "${KEEP_RAW:-0}" != 1 ]; then rm -f "$acexmldir/$dir/$class.xml" "$acexmldir/$dir/$class".step*.xml; fi
  echo
}

prep_chain 'anatomy_term' Anatomy_term anatomy_term anatomy_term_mapping.properties Anatomy_term_prepped.xml prep_anatomy_term.pl
prep_chain 'life stage' Life_stage life_stage life_stage_mapping.properties purified_life_stage.xml purify_xace.pl
prep_chain 'phenotype' Phenotype phenotype phenotype_mapping.properties purified_phenotype.xml purify_xace.pl
# RNAi is prepared by split_deploy/rnai.sh (it needs gene/gene_ids.txt to drop references to genes that are not loaded)
prep_chain 'molecule' Molecule molecule molecule_mapping.properties prepped_molecule.xml prep_molecule.pl
prep_chain 'SO term' SO_term so_term so_term_mapping.properties prepped_so_term.xml prepped_so_term.pl
prep_chain 'WBProcess' WBProcess wbprocess wbprocess_mapping.properties prepped_wbprocess.xml prepped_wbprocess.pl

#################### species #####################
# project.xml reads species/XML. The curated support/XML/Species.xml (organisms with their taxon ids) is the source;
# the AceDB Species dump is not loaded.
echo 'species'
mkdir -vp "$acexmldir/species/XML"
put_mapping species species_mapping.properties
cp -v "$intermine/support/XML/Species.xml" "$acexmldir/species/XML/Species.xml" || die "support/XML/Species.xml"
mkdir -p "$datadir/entrez-organism/build/"
echo

################### id resolver ##################
echo 'ncbi'
if [ ! -s "$datadir/ncbi/gene_info" ];then
  fetch "ftp://ftp.ncbi.nih.gov/gene/DATA/gene_info.gz" "$datadir/ncbi/gene_info" gz || die "NCBI gene_info"
else
  echo 'NCBI gene_info already deployed'
fi
echo

echo 'wormid'
mkdir -p "$datadir/worm"
cp -v "$testlab/deploy/panther/wormid" "$datadir/worm" || die "wormid"
echo

echo 'idresolver'
mkdir -p "$datadir/idresolver"
ln -sfn "$datadir/ncbi/gene_info" "$datadir/idresolver/entrez"
ln -sfn "$datadir/worm/wormid" "$datadir/idresolver/wormid"
echo

echo 'homologene'
if ! loaded "homologene"; then
  echo 'no homologene source in project.xml, skipped'
elif [ ! -s "$datadir/homologene/homologene.data" ];then
  fetch "ftp://ftp.ncbi.nih.gov/pub/HomoloGene/current/homologene.data" "$datadir/homologene/homologene.data" || die "homologene"
fi
echo

################### UniProt, InterPro, protein2ipr ##################
# uniprot.sh downloads the UniProt XML of the organisms of the uniprot-worm source, InterPro (interpro.xml, interpro2go) and
# the lines of protein2ipr.dat for the accessions of those UniProt files (the full file is never stored). See uniprot.sh.
echo 'UniProt and InterPro'
if ! loaded "uniprot-worm"; then
  echo 'no uniprot-worm source in project.xml, skipped'
else
  DATADIR="$datadir" bash "$testlab/deploy/uniprot.sh" || die "uniprot.sh failed"
fi
echo

################### split_deploy ##################
# pubreact.sh needs gene.sh and the Gene, Paper and Interaction dumps; it downloads Reactome, BioGRID and IntAct and
# fetches PubMed. gene.sh first (it writes gene/gene_ids.txt, the gene filter of the others, RNAi included); transcript.sh before variation.sh
# (the Allele source reads transcript/transcript_ids.txt); protein.sh after cds.sh (it reads the prepped CDS) and before
# homology_group.sh (the protein ids it keeps).
if [ "${SKIP_SPLIT:-0}" != 1 ]; then
  export DATADIR="$datadir" SOURCEDIR="$sourcedir" INTERMINE="$intermine"
  for s in gene paper laboratory transcript cds protein variation strain transgene construct \
           disease_model_annotation operon gene_class expression_pattern expression_cluster interaction rnai \
           rearrangement antibody person homology_group feature alliance pubreact
  do
    # alliance needs the AllianceMine data dir (ALLIANCE_SRC, see split_deploy/alliance.sh); optional
    if [ "$s" = alliance ] && [ -z "${ALLIANCE_SRC:-}" ]; then echo "=== split_deploy/alliance.sh skipped (ALLIANCE_SRC not set)"; continue; fi
    echo "=== split_deploy/$s.sh"
    bash "$testlab/deploy/split_deploy/$s.sh" "$wbrel" || die "split_deploy/$s.sh failed"
  done
fi

echo
echo 'Success: deployment and pre-processing complete'
echo

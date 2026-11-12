#!/bin/bash

# set -x
#Paulo Nuin Jan 2015, modified Feb 15 - Aug 2016, Feb 2018

# TODO: not process XML files already processed

#set the version to be accessed
wbrel="$1"
echo 'Release version' "$wbrel"


#################### Species ####################
#                                               #
#  species to be transferred                    #
#  key:value structure with species             #
#  "name" and BioProject number                 #
#  required in order to get the right           #
#  directory and file                           #
#                                               #
#################### Species ####################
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

# declare -A species=(["c_elegans"]="PRJNA13758")
echo 'Deploying ' "$species"
echo
#sourcedir='/mnt/data/acedb_dumps/WS265/WS265-test-data'
sourcedir='/root/data/acedb_dumps/'$wbrel'' # <---- XML dump location
echo "$sourcedir"

# example test data /root/data/acedb_dumps/WS261/WS261-test-data
# sourcedir='/Users/nuin/Dropbox/intermine/WS262-test-data/'

echo 'Source directory is at' "$sourcedir"
echo
#################### Main dirs ##################
#                                               #
#  datadir - main data directory                #
#  acexmldir - subdir for AceDB XML files       #
#  pp - pre-processing dir with perl and bash   #
#                                               #
#################### Species ####################

intermine='/opt/intermine/wormmine'
datadir='/root/data/mine_input/datadir'$wbrel''
acexmldir=$datadir'/wormbase-acedb'
testlab=$intermine'/support/scripts/'
# compara=$intermine'/support/scripts/deploy/compara'


echo 'WormMine code is at ' "$intermine"
echo 'WormMine datadir is at ' "$datadir"
echo 'AceDB directory is at ' "$acexmldir"
echo 'Perl scripts are at ' "$testlab"
echo

################### FTP ########################
################## Species ####################
for spe in "${!species[@]}"
do
  echo species: "$spe" "${species["$spe"]}"

  #################### get the protein data ####################
  echo 'Getting protein data'
  mkdir -vp "$datadir""/fasta/""$spe""/proteins/raw"
  mkdir -vp "$datadir""/fasta/""$spe""/proteins/prepped"
  cd "$datadir""/fasta/""$spe""/proteins/raw" || exit
  if [ ! -f "$spe"."${species["$spe"]}"."$wbrel".protein.fa ]; then
    echo "$spe"."${species["$spe"]}"."$wbrel".protein.fa 'not found'
    echo 'transferring ' "$spe"."${species["$spe"]}"."$wbrel".protein.fa
    echo 'ftp into' "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species["$spe"]}""/""$spe"".""${species["$spe"]}"".""$wbrel"".protein.fa.gz"
    wget -q  -O "$spe"."${species["$spe"]}"."$wbrel".protein.fa.gz "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species["$spe"]}""/""$spe"".""${species["$spe"]}"".""$wbrel"".protein.fa.gz"
    gunzip -v "$spe"."${species["$spe"]}"."$wbrel".protein.fa.gz
  else
    echo "$spe"."${species["$spe"]}"."$wbrel".protein.fa 'found, not transferring'
  fi
    echo 'Pre-processing protein FASTA file'
    awk '{ if (NF > 1) {split($2,res,"="); print ">"res[2]} else {print}}' < "$spe"."${species["$spe"]}"."$wbrel".protein.fa > "$datadir""/fasta/""$spe""/proteins/prepped/""$spe"."${species["$spe"]}"."$wbrel".protein.final.fa
  echo
done

declare -A species2=(["c_elegans"]="PRJNA13758")

for spe in "${!species2[@]}"
do
  echo species: "$spe" "${species2["$spe"]}"

  #################### get the genomic data ####################
  echo 'Getting genomic data'
  mkdir -vp "$datadir"'/fasta/'"$spe""/genomic"
  cd "$datadir"'/fasta/'"$spe""/genomic" || exit
  if [ ! -f "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa ]; then
    echo "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa 'not found'
    echo 'transferring ' "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa.gz
    wget -q  -O "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa.gz "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species2["$spe"]}""/""$spe"".""${species2["$spe"]}"".""$wbrel"".genomic.fa.gz"
    gunzip  -v "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa.gz
  else
    echo "$spe"."${species2["$spe"]}"."$wbrel".genomic.fa 'found, not transferring'
  fi
  echo


  echo 'Getting Transcript FASTA'
  mkdir -vp "$datadir""/fasta/""$spe""/transcript/raw"
  mkdir -vp "$datadir""/fasta/""$spe""/transcript/final"
  cd "$datadir""/fasta/""$spe""/transcript/raw" || exit
  if [ ! -f "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa ]; then
    echo "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa 'not found'
    echo 'transferring' "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa
    wget -q  -O "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa.gz "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species2["$spe"]}""/""$spe"".""${species2["$spe"]}"".""$wbrel"".mRNA_transcripts.fa.gz"
    gunzip -v "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa.gz
  else
    echo "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa.gz 'found, not transferring'
  fi
  echo 'Pre-processing Transcript FASTA file'
    sed  's/>/>Transcript:/g' "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.fa > "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.prepped.fa
    sed 's/gene=.*//g' "$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.prepped.fa > ../final/"$spe"."${species2["$spe"]}"."$wbrel".mRNA_transcripts.prepped.fa
  echo


  echo 'Getting CDS FASTA'
  mkdir -vp "$datadir""/fasta/""$spe""/cds/raw"
  mkdir -vp "$datadir""/fasta/""$spe""/cds/final"
  cd "$datadir""/fasta/""$spe""/cds/raw" || exit
  if [ ! -f "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa ]; then
    echo "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa 'not found'
    echo 'transferring' "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa
    wget -q -O "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa.gz "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species2["$spe"]}""/""$spe"".""${species2["$spe"]}"".""$wbrel"".CDS_transcripts.fa.gz"
    gunzip -v "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa.gz
  else
    echo "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa.gz 'found, not transferring'
  fi
  echo 'Pre-processing CDS FASTA file'
    sed 's/>/>CDS:/g' "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.fa > "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.prepped.fa
    sed 's/gene=.*//g' "$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.prepped.fa > ../final/"$spe"."${species2["$spe"]}"."$wbrel".CDS_transcripts.prepped.fa
  echo

  #################### get gff annotations ####################
  echo 'Getting gff data'
  mkdir -vp "$datadir"'/wormbase-gff3/raw'
  mkdir -vp "$datadir"'/wormbase-gff3/final'
  cd "$datadir"'/wormbase-gff3' || exit
  if [ ! -f raw/"$spe"."${species2["$spe"]}"."$wbrel".gff ]; then
    echo 'transferring' "$spe"."${species2["$spe"]}"."$wbrel".gff
    wget -q -O raw/"$spe"."${species2["$spe"]}"."$wbrel".gff.gz  "https://downloads.wormbase.org/releases/""$wbrel""/species/""$spe""/""${species2["$spe"]}""/""$spe"".""${species2["$spe"]}"".""$wbrel"".annotations.gff3.gz"
    gunzip -v raw/"$spe"."${species2["$spe"]}"."$wbrel".gff.gz
  else
    echo  raw/"$spe"."${species2["$spe"]}"."$wbrel".gff 'found'
  fi
  if [ ! -f final/"$spe"."${species2["$spe"]}"."$wbrel".prepped.gff ]; then
    echo 'Starting GFF3 pre-processing'
    bash "$intermine"/support/scripts/gff3/scrape_gff3.sh "$datadir"/wormbase-gff3/raw/"$spe"."${species2["$spe"]}"."$wbrel".gff "$datadir"/wormbase-gff3/final/"$spe"."${species2["$spe"]}"."$wbrel".gff

    cd "$datadir""/wormbase-gff3/final" || exit
    python $testlab"/gff3/exon_processing.py" "$spe"."${species2["$spe"]}"."$wbrel".gff
    rm "$spe"."${species2["$spe"]}"."$wbrel".gff

    echo 'Done #########################'
  fi
  echo
done


#################### gene ontology ####################
mkdir -vp "$datadir""/go/"
if [ ! -f "$datadir"/go/gene_ontology.1_2.obo ];then
  echo 'Transferring gene ontology file'
  wget -q -O "$datadir"/go/gene_ontology.1_2.obo "https://downloads.wormbase.org/releases/""$wbrel""/ONTOLOGY/gene_ontology.""$wbrel"".obo"
else
  echo 'gene ontolgy file found'
fi
echo

#################### anatomy ontology #################
mkdir -vp "$datadir""/ontology/"
if [ ! -f "$datadir"/ontology/anatomy_ontology.obo ];then
  echo 'Transferring anatomy ontology file'
  wget -q -O "$datadir"/ontology/anatomy_ontology.obo "https://downloads.wormbase.org/releases/""$wbrel""/ONTOLOGY/anatomy_ontology.""$wbrel"".obo"
  sed -i '/subset:/d' "$datadir"/ontology/anatomy_ontology.obo
else
  echo 'anatomy ontolgy file found'
fi
echo

#################### disease ontology #################
mkdir -vp "$datadir""/ontology/"
if [ ! -f "$datadir"/ontology/disease_ontology.obo ];then
  echo 'Transferring anatomy ontology file'
  wget -q -O "$datadir"/ontology/disease_ontology.obo "https://downloads.wormbase.org/releases/""$wbrel""/ONTOLOGY/disease_ontology.""$wbrel"".obo"
else
  echo 'disease ontolgy file found'
fi
echo

#################### sequence ontology #################
# project.xml loads the SOTerm items from so.obo (source "so"). The package decision used the Alliance so.obo
# (data-version 2026-08-07, 2,409 terms: all 1,822 AceDB SO ids and all 60 Gene.biotype ids); put that file here
# beforehand, or the current release of the Sequence Ontology is downloaded.
mkdir -vp "$datadir""/ontology/"
if [ ! -f "$datadir"/ontology/so.obo ];then
  echo 'Transferring sequence ontology file'
  wget -q -O "$datadir"/ontology/so.obo "https://raw.githubusercontent.com/The-Sequence-Ontology/SO-Ontologies/master/Ontology_Files/so.obo"
else
  echo 'sequence ontology file found'
fi
echo

#################### phenotype ontology ################
mkdir -vp "$datadir""/ontology/"
if [ ! -f "$datadir"/ontology/phenotype_ontology.obo ];then
  echo 'Transferring anatomy ontology file'
  wget -q -O "$datadir"/ontology/phenotype_ontology.obo "https://downloads.wormbase.org/releases/""$wbrel""/ONTOLOGY/phenotype_ontology.""$wbrel"".obo"
else
  echo 'phenotype ontolgy file found'
fi
echo


#################### gene association #################
mkdir -vp "$datadir"'/go-annotation/raw/'
mkdir -vp "$datadir"'/go-annotation/final'

if [ ! -f "$datadir"'/go-annotation/final/gene_association_sorted_filtered.wb' ];then
  echo 'Transferring gene association file'
  wget -q -O "$datadir"'/go-annotation/raw/gene_association'."$wbrel".wb "https://downloads.wormbase.org/releases/""$wbrel""/ONTOLOGY/gene_association.""$wbrel"".wb"
  echo 'Sorting'
  sort -k 2,2 "$datadir"'/go-annotation/raw/gene_association'."$wbrel".wb > "$datadir"'/go-annotation/raw/gene_association_sorted.wb'
  echo 'Filtering'
  bash $testlab'/go-annotation/filter_out_uniprot.sh' "$datadir"'/go-annotation/raw/gene_association_sorted.wb' "$datadir"'/go-annotation/final/gene_association_sorted_filtered.wb'
else
  echo 'gene association file found'
fi
echo

################### AceDB processing #################
# From WS298 the classes below are prepared by split_deploy/*.sh (gene.sh first, then paper, laboratory,
# interaction, strain, transgene, construct, disease_model_annotation, operon, gene_class, expression_pattern,
# expression_cluster, transcript, variation). Those scripts use wb-acedb/prep_acedb_text.pl (inline markup and entities stay
# inside the text values) and remove references to genes the Gene source does not load
# (wb-acedb/prep_gene_ids.py, filter_gene_refs.py). The blocks below keep the older prep for the other classes.
######################################################

#################### anatomy term ####################
echo 'anatomy_term'
mkdir -vp "$datadir"/wormbase-acedb/anatomy_term/XML
mkdir -vp "$datadir"/wormbase-acedb/anatomy_term/mapping
if [ ! -f "$datadir"'/wormbase-acedb/anatomy_term/XML/Anatomy_term_prepped.xml' ];then
  cp -v "$sourcedir"/Anatomy_term.xml "$acexmldir"/anatomy_term/Anatomy_term.xml
  cp -v $intermine'/support/properties_xpath/anatomy_term_mapping.properties' "$datadir"'/wormbase-acedb/anatomy_term/mapping/'
  perl $testlab'/wb-acedb/prep_anatomy_term.pl' "$datadir"'/wormbase-acedb/anatomy_term/Anatomy_term.xml' "$datadir"'/wormbase-acedb/anatomy_term/XML/Anatomy_term_prepped.xml'
else
  echo 'Anatomy_term file processed'
fi
echo


# cds: prepared by split_deploy/*.sh

# expression cluster: prepared by split_deploy/*.sh

# expression pattern: prepared by split_deploy/*.sh

# gene: prepared by split_deploy/*.sh

#################### life stage #####################
echo 'life stage'
mkdir -vp "$datadir"/wormbase-acedb/life_stage/XML
mkdir -vp "$datadir"/wormbase-acedb/life_stage/mapping
if [ ! -f "$datadir"'/wormbase-acedb/life_stage/XML/purified_life_stage.xml' ];then
  cp "$sourcedir"/Life_stage.xml "$acexmldir"/life_stage/Life_stage.xml
  cp $intermine'/support/properties_xpath/life_stage_mapping.properties' "$datadir"'/wormbase-acedb/life_stage/mapping/'
  perl $testlab'/wb-acedb/purify_xace.pl' "$datadir"'/wormbase-acedb/life_stage/Life_stage.xml' "$datadir"'/wormbase-acedb/life_stage/XML/purified_life_stage.xml'
else
  echo 'Life_stage file processed'
fi
echo


#################### phenotype #####################
echo 'phenotype'
mkdir -vp "$datadir"/wormbase-acedb/phenotype/XML
mkdir -vp "$datadir"/wormbase-acedb/phenotype/mapping
if [ ! -f "$datadir"'/wormbase-acedb/phenotype/XML/purified_phenotype.xml' ];then
  cp -v "$sourcedir"/Phenotype.xml "$acexmldir"/phenotype/Phenotype.xml
  cp -v $intermine'/support/properties_xpath/phenotype_mapping.properties' "$datadir"'/wormbase-acedb/phenotype/mapping'
  perl $testlab'/wb-acedb/purify_xace.pl' "$datadir"'/wormbase-acedb/phenotype/Phenotype.xml' "$datadir"'/wormbase-acedb/phenotype/XML/purified_phenotype.xml'
else
  echo 'Phenotype file processed'
fi
echo


# protein: prepared by split_deploy/*.sh

#################### species #####################
echo 'species'
mkdir -vp "$datadir"/wormbase-acedb/species/XML
mkdir -vp "$datadir"/wormbase-acedb/species/mapping
cp -v "$sourcedir"/Species.xml "$acexmldir"/species/Species.xml
cp -v "$intermine"'/support/properties_xpath/species_mapping.properties' "$datadir"'/wormbase-acedb/species/mapping'
mkdir -p "$datadir"/entrez-organism/build/
echo


# transcript: prepared by split_deploy/*.sh

#################### RNAi #######################
echo 'RNAi'
mkdir -vp "$datadir"/wormbase-acedb/RNAi/XML
mkdir -vp "$datadir"/wormbase-acedb/RNAi/mapping
if [ ! -f "$datadir"'/wormbase-acedb/RNAi/XML/prepped_clean_RNAi.xml' ];then
  cp -v "$sourcedir"/RNAi.xml "$acexmldir"/RNAi/RNAi.xml
  cp -v $intermine'/support/properties_xpath/RNAi_mapping.properties' "$datadir"'/wormbase-acedb/RNAi/mapping'
  perl $testlab'/wb-acedb/prep_RNAi.pl' "$datadir"'/wormbase-acedb/RNAi/RNAi.xml' "$datadir"'/wormbase-acedb/RNAi/prepped_RNAi.xml'
  perl $testlab'/wb-acedb/prep_wb-acedb-RNAi.pl' "$datadir"'/wormbase-acedb/RNAi/prepped_RNAi.xml' "$datadir"'/wormbase-acedb/RNAi/XML/prepped_clean_RNAi.xml'
else
  echo 'RNAi file processed'
fi
echo


#################### variation ##################
# prepared by split_deploy/variation.sh (gene-reference filter included)


# gene_class: prepared by split_deploy/*.sh

# strain: prepared by split_deploy/*.sh

#################### molecule  ###############
echo 'molecule'
mkdir -vp "$datadir"/wormbase-acedb/molecule/XML
mkdir -vp "$datadir"/wormbase-acedb/molecule/mapping
if [ ! -f "$datadir"'/wormbase-acedb/molecule/XML/prepped_molecule.xml' ];then
  cp -v "$sourcedir"/Molecule.xml "$acexmldir"/molecule/Molecule.xml
  cp -v $intermine'/support/properties_xpath/molecule_mapping.properties' "$datadir"'/wormbase-acedb/molecule/mapping'
  perl $testlab'/wb-acedb/prep_molecule.pl' "$datadir"'/wormbase-acedb/molecule/Molecule.xml' "$datadir"'/wormbase-acedb/molecule/XML/prepped_molecule.xml'
else
  echo 'Molecule file processed'
fi
echo


# interaction: prepared by split_deploy/*.sh

# transgene: prepared by split_deploy/*.sh

# construct: prepared by split_deploy/*.sh

# disease model: prepared by split_deploy/*.sh

#################### so term #############
echo 'SO term'
mkdir -vp "$datadir"/wormbase-acedb/so_term/XML
mkdir -vp "$datadir"/wormbase-acedb/so_term/mapping
if [ ! -f "$datadir"'/wormbase-acedb/so_term/XML/prepped_so_term.xml' ];then
  cp -v "$sourcedir"/SO_term.xml "$acexmldir"/so_term/SO_term.xml
  cp -v $intermine'/support/properties_xpath/so_term_mapping.properties' "$datadir"'/wormbase-acedb/so_term/mapping'
  perl $testlab'/wb-acedb/prepped_so_term.pl' "$datadir"'/wormbase-acedb/so_term/SO_term.xml' "$datadir"'/wormbase-acedb/so_term/XML/prepped_so_term.xml'
else
  echo 'SO term file processed'
fi
echo


#################### WBProcess #############
echo 'WBProcess'
mkdir -vp "$datadir"/wormbase-acedb/wbprocess/XML
mkdir -vp "$datadir"/wormbase-acedb/wbprocess/mapping
if [ ! -f "$datadir"'/wormbase-acedb/wbprocess/XML/prepped_wbprocess.xml' ];then
  cp -v "$sourcedir"/WBProcess.xml "$acexmldir"/wbprocess/WBProcess.xml
  cp -v $intermine'/support/properties_xpath/wbprocess_mapping.properties' "$datadir"'/wormbase-acedb/wbprocess/mapping'
  perl $testlab'/wb-acedb/prepped_wbprocess.pl' "$datadir"'/wormbase-acedb/wbprocess/WBProcess.xml' "$datadir"'/wormbase-acedb/wbprocess/XML/prepped_wbprocess.xml'
else
  echo 'WBProcess file processed'
fi
echo


# Operon: prepared by split_deploy/*.sh

################### id resolver ##################
echo 'ncbi'
if [ ! -f "$datadir"'/ncbi/gene_info' ];then
  mkdir -p "$datadir"'/ncbi'
  wget  -q -O "$datadir"'/ncbi/gene_info.gz' "ftp://ftp.ncbi.nih.gov/gene/DATA/gene_info.gz"
  gunzip -v "$datadir"'/ncbi/gene_info.gz'
else
  echo 'NCBI gene_info already deployed'
fi
echo

echo 'wormid'
mkdir -p "$datadir"'/worm'
cp -v "$testlab"'/deploy/panther/wormid' "$datadir"'/worm'
echo

echo 'idresolver'
mkdir -p "$datadir"'/idresolver'
ln -s "$datadir"'/ncbi/gene_info' "$datadir"'/idresolver/entrez'
ln -s "$datadir"'/worm/wormid' "$datadir"'/idresolver/wormid'
echo

echo 'homologene'
mkdir -p "$datadir"'/homologene'
wget ftp://ftp.ncbi.nih.gov/pub/HomoloGene/current/homologene.data -O "$datadir"/homologene/homologene.data



echo
echo 'Success: deployment and pre-processing complete'
echo





# ################### compara #####################
# echo 'compara - Human'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/human.xml' > $datadir'/ensemble/compara/6239_9606'
# python $compara/compara.py $compara'/human.xml' > $datadir'/ensembl/compara/6239_9606'

# echo 'compara - Zebra'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/zebra.xml' > $datadir'/ensembl/compara/6239_7955'
# python $compara/compara.py $compara'/zebra.xml' > $datadir'/ensembl/compara/6239_7955'

# echo 'compara - Mouse'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/mus.xml' > $datadir'/ensembl/compara/6239_10090'
# python $compara/compara.py $compara'/mus.xml' > $datadir'/ensembl/compara/6239_10090'

# echo 'compara - Drosophila'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/drosophila.xml' > $datadir'/ensembl/compara/6239_7227'
# python $compara/compara.py $compara'/drosophila.xml' > $datadir'/ensembl/compara/6239_7227'

# echo 'compara - Rat'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/rat.xml' > $datadir'/ensembl/compara/6239_10116'
# python $compara/compara.py $compara'/rat.xml' > $datadir'/ensembl/compara/6239_10116'


# echo 'compara - Yeast'
# mkdir -p $datadir'/ensembl/compara'
# # perl $compara'/compara.pl' $compara'/yeast.xml' > $datadir'/ensembl/compara/6239_4932'
# python $compara/compara.py $compara'/yeast.xml' > $datadir'/ensembl/compara/6239_4932'


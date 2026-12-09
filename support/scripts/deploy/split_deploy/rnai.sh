#!/bin/bash
# usage: rnai.sh [WSnnn]    (settings: see prep_env.sh)
# RNAi source: text prep, CDS prefix, then drop references to genes that the Gene source does not load
# (inhibitsGene would otherwise create an organism-less Gene stub for each; 1,191 of the 1,221 stubs in the
# scratch build). Run gene.sh first.
source "$(dirname "$0")/prep_env.sh"

echo 'RNAi'
prep_dirs RNAi
copy_mapping RNAi RNAi_mapping.properties
dump RNAi \
  | perl "$SCRIPTS/prep_RNAi.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/prep_wb-acedb-RNAi.pl" /dev/stdin /dev/stdout \
  | GENE_FILTER_STATS="$ACEDIR/RNAi/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/RNAi/XML/prepped_clean_RNAi.xml.gz"

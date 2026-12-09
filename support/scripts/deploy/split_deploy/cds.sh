#!/bin/bash
# usage: cds.sh [WSnnn]    (settings: see prep_env.sh)
# CDS source: purify, prep, drop tier 3 pilon CDS, gene-reference filter. Run gene.sh first.
source "$(dirname "$0")/prep_env.sh"
echo 'cds'
prep_dirs cds
copy_mapping cds cds_mapping.properties
dump CDS \
  | perl "$SCRIPTS/purify_xace.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/prep_wb-acedb-cds.pl" /dev/stdin /dev/stdout \
  | GENE_FILTER_STATS="$ACEDIR/cds/gene_filter_stats.json" drop_gene_refs --drop-objects "$PILON_ID" | gz > "$ACEDIR/cds/XML/prepped_CDS.xml.gz"

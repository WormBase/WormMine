#!/bin/bash
# usage: construct.sh [WSnnn]    (settings: see prep_env.sh)
# Construct source: text prep, gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'construct'
prep_dirs construct
copy_mapping construct construct_mapping.properties
dump Construct | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/construct/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/construct/XML/prepped_construct.xml.gz"

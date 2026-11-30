#!/bin/bash
# usage: antibody.sh [WSnnn]    (settings: see prep_env.sh)
# Antibody source: text prep, then drop references to genes that the Gene source does not load. Run gene.sh first.
source "$(dirname "$0")/prep_env.sh"

echo 'antibody'
prep_dirs antibody
copy_mapping antibody antibody_mapping.properties
dump Antibody | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/antibody/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/antibody/XML/prepped_antibody.xml.gz"

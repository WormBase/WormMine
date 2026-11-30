#!/bin/bash
# usage: gene_class.sh [WSnnn]    (settings: see prep_env.sh)
# Gene class source: text prep, gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'gene_class'
prep_dirs gene_class
copy_mapping gene_class gene_class_mapping.properties
dump Gene_class | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/gene_class/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/gene_class/XML/prepped_gene_class.xml.gz"

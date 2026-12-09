#!/bin/bash
# usage: operon.sh [WSnnn]    (settings: see prep_env.sh)
# Operon source: text prep, gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'operon'
prep_dirs operon
copy_mapping operon operon_mapping.properties
dump Operon | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/operon/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/operon/XML/prepped_operon.xml.gz"

#!/bin/bash
# usage: strain.sh [WSnnn]    (settings: see prep_env.sh)
# Strain source: text prep (inline markup such as <delta> stays inside the text value), then drop references to
# genes that the Gene source does not load (7 of 2,132 genes in an eighth of WS298). Run gene.sh first.
source "$(dirname "$0")/prep_env.sh"

echo 'strain'
prep_dirs strain
copy_mapping strain strain_mapping.properties
dump Strain | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/strain/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/strain/XML/prepped_strain.xml.gz"

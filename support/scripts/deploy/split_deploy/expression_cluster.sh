#!/bin/bash
# usage: expression_cluster.sh [WSnnn]    (settings: see prep_env.sh)
# Expression cluster source: purify, gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'expression cluster'
prep_dirs expr_cluster
copy_mapping expr_cluster expr_cluster_mapping.properties
dump Expression_cluster \
  | perl "$SCRIPTS/purify_xace.pl" /dev/stdin /dev/stdout \
  | GENE_FILTER_STATS="$ACEDIR/expr_cluster/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/expr_cluster/XML/purified_expression_cluster.xml.gz"

#!/bin/bash
# usage: expression_pattern.sh [WSnnn]    (settings: see prep_env.sh)
# Expression pattern source: text prep with entity decoding (the dump escapes & as &amp; and CDATA keeps it), gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'expr_pattern'
prep_dirs expr_pattern
copy_mapping expr_pattern expr_pattern_mapping.properties
dump Expr_pattern | text_prep --decode-entities \
  | GENE_FILTER_STATS="$ACEDIR/expr_pattern/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/expr_pattern/XML/prepped_expr_pattern.xml.gz"

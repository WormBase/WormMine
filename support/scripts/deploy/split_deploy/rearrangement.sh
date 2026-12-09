#!/bin/bash
# usage: rearrangement.sh [WSnnn]    (settings: see prep_env.sh)
# Rearrangement source (Df, Dp, translocations, balancers): text prep, then drop references to genes that the
# Gene source does not load. Run gene.sh first. Loads after strain (Strain.rearrangements is the reverse side).
source "$(dirname "$0")/prep_env.sh"

echo 'rearrangement'
prep_dirs rearrangement
copy_mapping rearrangement rearrangement_mapping.properties
dump Rearrangement | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/rearrangement/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/rearrangement/XML/prepped_rearrangement.xml.gz"

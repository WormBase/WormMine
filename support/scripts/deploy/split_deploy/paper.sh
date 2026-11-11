#!/bin/bash
# usage: paper.sh [WSnnn]    (settings: see prep_env.sh)
# Paper source (Publication, Author): prep_paper.pl, then gene-reference filter.
# Drops the invalid shell objects (rejected_invalid_paper_ids.txt), removes the repeated PMID, fixes garbled
# gene ids. Must load before every source that carries a publications reference (project.xml order).
source "$(dirname "$0")/prep_env.sh"

echo 'paper'
prep_dirs paper
copy_mapping paper paper_mapping.properties paper_entities_mapping.properties
tmp="$(mktemp -d "${TMPDIR:-/tmp}/paper_prep.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
dump Paper > "$tmp/Paper.xml"
perl "$SCRIPTS/prep_paper.pl" "$tmp/Paper.xml" "$tmp/prepped_paper.xml" "$ACEDIR/paper/rejected_invalid_paper_ids.txt"
GENE_FILTER_STATS="$ACEDIR/paper/gene_filter_stats.json" drop_gene_refs < "$tmp/prepped_paper.xml" | gz > "$ACEDIR/paper/XML/prepped_paper.xml.gz"

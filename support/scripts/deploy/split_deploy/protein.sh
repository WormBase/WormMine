#!/bin/bash
# usage: protein.sh [WSnnn]    (settings: see prep_env.sh)
# Protein source: prep, species purge, drop tier 3 pilon proteins. Run gene.sh first.
# purge_protein.pl needs real files (it prints progress on stdout), so the purged text goes through a temp file.
source "$(dirname "$0")/prep_env.sh"
echo 'protein'
prep_dirs protein
copy_mapping protein protein_mapping.properties
purged="$(mktemp "${TMPDIR:-/tmp}/purged_protein.XXXXXX")"
trap 'rm -f "$purged"' EXIT
dump Protein \
  | perl "$SCRIPTS/prep_wb-acedb-protein.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/purge_protein.pl" /dev/stdin "$purged" "$SCRIPTS/species_whitelist.txt" "$ACEDIR/protein/rejected_by_purge.xml" > /dev/null
GENE_FILTER_STATS="$ACEDIR/protein/gene_filter_stats.json" drop_gene_refs --drop-objects "$PILON_ID" < "$purged" \
  | gz > "$ACEDIR/protein/XML/purged_prepped_protein.xml.gz"

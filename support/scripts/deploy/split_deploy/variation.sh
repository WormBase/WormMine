#!/bin/bash
# usage: variation.sh [WSnnn]    (settings: see prep_env.sh)
# Variation (Allele) source: purify_variation.pl (CDATA around the text values, "<large>" tags), then drop references
# to genes that the Gene source does not load (WS298: 16 ids in the first 200,000 alleles; without the filter each one
# becomes a Gene stub without organism). Run gene.sh first. Run transcript.sh before the load: the Allele source reads
# transcript/transcript_ids.txt (project.xml, transcript.ids.file).
source "$(dirname "$0")/prep_env.sh"

echo 'variation'
prep_dirs variation
copy_mapping variation variation_mapping.properties
tmp="$(mktemp -d "${TMPDIR:-/tmp}/variation_prep.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
dump Variation > "$tmp/Variation.xml"
perl "$SCRIPTS/purify_variation.pl" "$tmp/Variation.xml" "$tmp/prepped_variation.xml"
rm -f "$tmp/Variation.xml"
GENE_FILTER_STATS="$ACEDIR/variation/gene_filter_stats.json" drop_gene_refs < "$tmp/prepped_variation.xml" | gz > "$ACEDIR/variation/XML/prepped_variation.xml.gz"

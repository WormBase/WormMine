#!/bin/bash
# usage: transcript.sh [WSnnn]    (settings: see prep_env.sh)
# Transcript source: purify, prep, gene-reference filter.
source "$(dirname "$0")/prep_env.sh"

echo 'transcript'
prep_dirs transcript
copy_mapping transcript transcript_mapping.properties
dump Transcript \
  | perl "$SCRIPTS/purify_xace.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/prep_wb-acedb-transcript.pl" /dev/stdin /dev/stdout \
  | GENE_FILTER_STATS="$ACEDIR/transcript/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/transcript/XML/prepped_transcript.xml.gz"

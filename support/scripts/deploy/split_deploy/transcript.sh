#!/bin/bash
# usage: transcript.sh [WSnnn]    (settings: see prep_env.sh)
# Transcript source: purify, prep, gene-reference filter, then transcript/transcript_ids.txt, the ids of the loaded
# transcripts. The Allele source reads that file (property transcript.ids.file in project.xml) and creates an
# AlleleTranscriptEffect only for those transcripts, so no Transcript stubs appear. Run before the variation load.
source "$(dirname "$0")/prep_env.sh"

echo 'transcript'
prep_dirs transcript
copy_mapping transcript transcript_mapping.properties
dump Transcript \
  | perl "$SCRIPTS/purify_xace.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/prep_wb-acedb-transcript.pl" /dev/stdin /dev/stdout \
  | GENE_FILTER_STATS="$ACEDIR/transcript/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/transcript/XML/prepped_transcript.xml.gz"
zcat "$ACEDIR/transcript/XML/prepped_transcript.xml.gz" | sed -n 's/^<Transcript>//p' | sed 's/[[:space:]]*$//' | sort -u > "$ACEDIR/transcript/transcript_ids.txt"
echo "transcript ids: $(wc -l < "$ACEDIR/transcript/transcript_ids.txt")"

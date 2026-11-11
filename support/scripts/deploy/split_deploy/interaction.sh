#!/bin/bash
# usage: interaction.sh [WSnnn]    (settings: see prep_env.sh)
# Interaction source: text prep, gene-reference filter, split into curated and predicted interactions
# (two sources in project.xml, two mapping files).
source "$(dirname "$0")/prep_env.sh"

echo 'interaction'
prep_dirs interaction
mkdir -vp "$ACEDIR/interaction/XML_curated" "$ACEDIR/interaction/XML_predicted"
copy_mapping interaction interaction_mapping.properties interaction_mapping_predicted.properties
tmp="$(mktemp -d "${TMPDIR:-/tmp}/interaction_prep.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
dump Interaction | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/interaction/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/interaction/XML/prepped_interaction.xml.gz"
python3 "$SCRIPTS/split_interaction.py" "$ACEDIR/interaction/XML/prepped_interaction.xml.gz" \
  "$ACEDIR/interaction/XML_curated/prepped_interaction_curated.xml.gz" \
  "$ACEDIR/interaction/XML_predicted/prepped_interaction_predicted.xml.gz"
# the unsplit file would be read by nothing, but a source pointed at XML/ would load every interaction twice
rm -v "$ACEDIR/interaction/XML/prepped_interaction.xml.gz"

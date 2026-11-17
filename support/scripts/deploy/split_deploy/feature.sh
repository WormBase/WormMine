#!/bin/bash
# usage: feature.sh [WSnnn]    (settings: see prep_env.sh)
# Feature source (class Feature, a SequenceFeature): history features and everything the mapping does not read are
# removed by prep_feature.py, then text prep and the gene-reference filter. Run gene.sh first.
#   FEATURE_DROP_METHODS  comma separated Method values to leave out (default history_feature,history). The RNA-seq
#                         defined features (SL1,SL2,polyA_site,transcription_end_site,TSS_region,DNaseI_hypersensitive_site)
#                         are 83 percent of the objects: add them here to load about 150,000 Feature items instead of 881,000.
source "$(dirname "$0")/prep_env.sh"

echo 'feature'
prep_dirs feature
copy_mapping feature feature_mapping.properties
dump Feature \
  | python3 "$SCRIPTS/prep_feature.py" --drop-methods "${FEATURE_DROP_METHODS:-history_feature,history}" --stats "$ACEDIR/feature/prep_stats.json" \
  | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/feature/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/feature/XML/prepped_feature.xml.gz"

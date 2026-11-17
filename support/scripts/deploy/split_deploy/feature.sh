#!/bin/bash
# usage: feature.sh [WSnnn]    (settings: see prep_env.sh)
# Feature source (class Feature, a SequenceFeature): history features and everything the mapping does not read are
# removed by prep_feature.py, then text prep and the gene-reference filter. Run gene.sh first.
#   FEATURE_DROP_METHODS  comma separated Method values to leave out. Default (WS298 full build):
#                         history_feature,history,SL1,SL2,polyA_site,transcription_end_site,TSS_region,DNaseI_hypersensitive_site
#                         = the retired history features plus the six RNA-seq / DNase defined classes. Those are 512,000 of the
#                         881,000 live features (58 percent), have no location and
#                         no chromosome in the mapping, only an organism, a Method and (for 98,000 of them) an associated gene,
#                         and would add 512,000 items and 100,000 Gene links for no query a user can run (no coordinates).
#                         Result: 368,681 Feature items. What stays is the regulatory part: TF_binding_site_region (327,166,
#                         ChIP-seq regions bound by the product of 180 transcription factor genes: 364,720 boundByGenes links,
#                         one gene, WBGene00000123, bound by 66,713 of them), three_prime_UTR, histone_binding_site_region,
#                         enhancer, segmental_duplication etc.
#                         To load everything except history:  FEATURE_DROP_METHODS=history_feature,history
#                         To drop the ChIP regions too (about 41,000 Feature items, no 66,000 member Gene.boundFeatures
#                         collection, the full-data converter run took 29 min with all 881,000):
#                         FEATURE_DROP_METHODS=history_feature,history,SL1,SL2,polyA_site,transcription_end_site,TSS_region,DNaseI_hypersensitive_site,TF_binding_site_region,histone_binding_site_region
source "$(dirname "$0")/prep_env.sh"

FEATURE_DEFAULT_DROP=history_feature,history,SL1,SL2,polyA_site,transcription_end_site,TSS_region,DNaseI_hypersensitive_site
echo 'feature'
prep_dirs feature
copy_mapping feature feature_mapping.properties
dump Feature \
  | python3 "$SCRIPTS/prep_feature.py" --drop-methods "${FEATURE_DROP_METHODS:-$FEATURE_DEFAULT_DROP}" --stats "$ACEDIR/feature/prep_stats.json" \
  | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/feature/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/feature/XML/prepped_feature.xml.gz"

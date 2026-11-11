#!/bin/bash
# usage: disease_model_annotation.sh [WSnnn]    (settings: see prep_env.sh)
# Disease model annotation source: text prep, gene-reference filter. Loads after transgene.
source "$(dirname "$0")/prep_env.sh"

echo 'disease_model_annotation'
prep_dirs disease_model_annotation
copy_mapping disease_model_annotation disease_model_annotation_mapping.properties
dump Disease_model_annotation | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/disease_model_annotation/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/disease_model_annotation/XML/prepped_disease_model_annotation.xml.gz"

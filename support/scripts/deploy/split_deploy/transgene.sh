#!/bin/bash
# usage: transgene.sh [WSnnn]    (settings: see prep_env.sh)
# Transgene source: text prep. Must load before disease_model_annotation.
source "$(dirname "$0")/prep_env.sh"

echo 'transgene'
prep_dirs transgene
copy_mapping transgene transgene_mapping.properties
dump Transgene | text_prep | gz > "$ACEDIR/transgene/XML/prepped_transgene.xml.gz"

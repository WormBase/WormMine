#!/bin/bash
# usage: strain.sh [WSnnn]    (settings: see prep_env.sh)
# Strain source: text prep (inline markup such as <delta> stays inside the text value).
source "$(dirname "$0")/prep_env.sh"

echo 'strain'
prep_dirs strain
copy_mapping strain strain_mapping.properties
dump Strain | text_prep | gz > "$ACEDIR/strain/XML/prepped_strain.xml.gz"

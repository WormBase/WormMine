#!/bin/bash
# Worm subset of the Alliance release files for the alliance-* sources.
#   ALLIANCE_SRC  Alliance data dir with fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv and api/{molecular-interactions,
#                 gene-descriptions,disease-alliance}.tsv, as fetched for AllianceMine (required)
# Output: $DATADIR/alliance/9.2.0/. Independent of gene.sh: the converters create no genes the mine lacks
# (every Alliance worm gene and partner gene is in Gene.xml).
source "$(dirname "$0")/prep_env.sh"

: "${ALLIANCE_SRC:?set ALLIANCE_SRC to the Alliance data directory}"
mkdir -vp "$DATADIR/alliance/9.2.0"
python3 -I "$INTERMINE/support/alliance/prepare_alliance_data.py" "$ALLIANCE_SRC" "$DATADIR/alliance/9.2.0"

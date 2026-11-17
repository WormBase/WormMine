#!/bin/bash
# Worm subset of the Alliance release files for the alliance-* sources.
#   ALLIANCE_SRC  Alliance data dir with fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv, api/gene-descriptions.tsv and api/disease-alliance.tsv and api/alliance-genes.tsv, as fetched for AllianceMine (required)
# Output: $DATADIR/alliance/9.2.0/. Independent of gene.sh: the converters create no genes the mine lacks
# (every Alliance worm gene is in Gene.xml; partner genes of the orthologs get the same ids as Panther's).
source "$(dirname "$0")/prep_env.sh"

: "${ALLIANCE_SRC:?set ALLIANCE_SRC to the Alliance data directory}"
mkdir -vp "$DATADIR/alliance/9.2.0"
# Panther RefGenomeOrthologs (optional): its partner genes get their symbol from api/alliance-genes.tsv too
PANTHER_FILE="${PANTHER_FILE:-$DATADIR/panther/RefGenomeOrthologs}" \
python3 -I "$INTERMINE/support/alliance/prepare_alliance_data.py" "$ALLIANCE_SRC" "$DATADIR/alliance/9.2.0"

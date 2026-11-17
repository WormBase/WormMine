#!/bin/bash
# Worm subset of the Alliance release files for the alliance-* sources.
#   ALLIANCE_SRC  Alliance data dir with fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv, api/gene-descriptions.tsv and api/disease-alliance.tsv and api/alliance-genes.tsv, as fetched for AllianceMine (required)
# Output: $DATADIR/alliance/9.2.0/. Independent of gene.sh: the converters create no genes the mine lacks
# (every Alliance worm gene is in Gene.xml; partner genes of the orthologs get the same ids as Panther's).
source "$(dirname "$0")/prep_env.sh"

: "${ALLIANCE_SRC:?set ALLIANCE_SRC to the Alliance data directory}"
mkdir -vp "$DATADIR/alliance/9.2.0"
# Panther RefGenomeOrthologs (plain or .gz): its partner genes get their symbol from api/alliance-genes.tsv too.
# Run this after panther.sh; a missing file stops the script (prepare_alliance_data.py) instead of dropping the symbols.
PANTHER_FILE="${PANTHER_FILE:-$DATADIR/panther/RefGenomeOrthologs}"
[ -e "$PANTHER_FILE" ] || [ ! -e "$PANTHER_FILE.gz" ] || PANTHER_FILE="$PANTHER_FILE.gz"
export PANTHER_FILE
python3 -I "$INTERMINE/support/alliance/prepare_alliance_data.py" "$ALLIANCE_SRC" "$DATADIR/alliance/9.2.0"

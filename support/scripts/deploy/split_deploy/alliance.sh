#!/bin/bash
# Worm subset of the Alliance release files for the alliance-* sources.
#   ALLIANCE_SRC  Alliance data dir with fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv, api/gene-descriptions.tsv and api/disease-alliance.tsv and api/alliance-genes.tsv, as fetched for AllianceMine (required)
# Output: $DATADIR/alliance/9.2.0/. Independent of gene.sh: the converters create no genes the mine lacks
# (every Alliance worm gene is in Gene.xml; partner genes of the orthologs get the same ids as Panther's).
source "$(dirname "$0")/prep_env.sh"

: "${ALLIANCE_SRC:?set ALLIANCE_SRC to the Alliance data directory}"
mkdir -vp "$DATADIR/alliance/9.2.0"
# Panther RefGenomeOrthologs (plain or .gz): its partner genes get their symbol from api/alliance-genes.tsv too.
# Run this after panther.sh (it rewrites the Panther file, see below); a missing file stops the script (prepare_alliance_data.py) instead of dropping the symbols.
PANTHER_FILE="${PANTHER_FILE:-$DATADIR/panther/RefGenomeOrthologs}"
[ -e "$PANTHER_FILE" ] || [ ! -e "$PANTHER_FILE.gz" ] || PANTHER_FILE="$PANTHER_FILE.gz"
# Panther names some partner genes by a versioned Ensembl id, a zgc name or an id the Alliance has merged; prepare_panther.py rewrites
# them to the Alliance primary id so they merge with the Alliance partner genes and get a symbol. The panther source reads every
# file of $DATADIR/panther, so the rewritten file replaces RefGenomeOrthologs there and the original is kept in $DATADIR/panther_raw
# (the input of every later run).
RAW_DIR="$DATADIR/panther_raw"
mkdir -p "$RAW_DIR"
case "$PANTHER_FILE" in
  *.gz) RAW="$RAW_DIR/RefGenomeOrthologs.gz";;
  *) RAW="$RAW_DIR/RefGenomeOrthologs";;
esac
[ -e "$RAW" ] || cp -v "$PANTHER_FILE" "$RAW"
python3 -I "$INTERMINE/support/alliance/prepare_panther.py" "$RAW" "$ALLIANCE_SRC/api/alliance-genes.tsv" "$DATADIR/panther/RefGenomeOrthologs" \
  "$DATADIR/alliance/9.2.0/panther_rewrites.tsv" || { cp -v "$RAW" "$PANTHER_FILE"; exit 1; }
rm -f "$DATADIR/panther/RefGenomeOrthologs.gz"
PANTHER_FILE="$DATADIR/panther/RefGenomeOrthologs"
export PANTHER_FILE
python3 -I "$INTERMINE/support/alliance/prepare_alliance_data.py" "$ALLIANCE_SRC" "$DATADIR/alliance/9.2.0"

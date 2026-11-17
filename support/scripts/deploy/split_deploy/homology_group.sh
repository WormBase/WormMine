#!/bin/bash
# usage: homology_group.sh [WSnnn]    (settings: see prep_env.sh)
# HomologyGroup source: groups that have a C. elegans protein loaded by the Protein source, with only those protein
# references (prep_homology_group.py). The protein ids are read from protein/XML (run protein.sh first); without it
# they are taken from the Protein dump. Text prep afterwards. Loads after protein.
source "$(dirname "$0")/prep_env.sh"

echo 'homology_group'
prep_dirs homology_group
copy_mapping homology_group homology_group_mapping.properties
ids="$ACEDIR/homology_group/protein_ids.txt"
prepped=$(ls "$ACEDIR"/protein/XML/*.xml.gz 2>/dev/null | head -n 1 || true)
if [ -n "$prepped" ]; then
  zcat "$prepped" | grep '^<Protein>CE' | sed 's/^<Protein>//; s/[[:space:]]*$//' | sort -u > "$ids"
else
  echo "WARNING: protein/XML missing, protein ids taken from the Protein dump (all C. elegans proteins, pilon included)" >&2
  dump Protein | grep '^<Protein>CE' | sed 's/^<Protein>//; s/[[:space:]]*$//' | sort -u > "$ids"
fi
echo "C. elegans protein ids: $(wc -l < "$ids")"
dump Homology_group \
  | python3 "$SCRIPTS/prep_homology_group.py" --protein-ids "$ids" --stats "$ACEDIR/homology_group/prep_stats.json" \
  | text_prep | gz > "$ACEDIR/homology_group/XML/prepped_homology_group.xml.gz"

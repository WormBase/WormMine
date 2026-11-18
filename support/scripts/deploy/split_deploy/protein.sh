#!/bin/bash
# usage: protein.sh [WSnnn]    (settings: see prep_env.sh)
# Protein source: prep, species purge, genes via the CDS link (Gene.proteins), drop tier 3 pilon proteins.
# Run gene.sh and cds.sh first (add_protein_genes.py reads the prepped CDS file).
# purge_protein.py (same output as purge_protein.pl, which took about 5 hours on the WS298 dump) writes to a temp file; add_protein_genes.py reads it twice.
source "$(dirname "$0")/prep_env.sh"
echo 'protein'
prep_dirs protein
copy_mapping protein protein_mapping.properties
purged="$(mktemp "${TMPDIR:-/tmp}/purged_protein.XXXXXX")"
trap 'rm -f "$purged"' EXIT
dump Protein \
  | perl "$SCRIPTS/prep_wb-acedb-protein.pl" /dev/stdin /dev/stdout \
  | python3 -I "$SCRIPTS/purge_protein.py" /dev/stdin "$purged" "$SCRIPTS/species_whitelist.txt" "$ACEDIR/protein/rejected_by_purge.xml"
cds_file="$ACEDIR/cds/XML/prepped_CDS.xml.gz"
[ -s "$cds_file" ] || { echo "ERROR: $cds_file missing, run cds.sh first" >&2; exit 1; }
python3 "$SCRIPTS/add_protein_genes.py" --cds "$cds_file" --stats "$ACEDIR/protein/protein_genes_stats.json" "$purged" \
  | GENE_FILTER_STATS="$ACEDIR/protein/gene_filter_stats.json" drop_gene_refs --drop-objects "$PILON_ID" \
  | gz > "$ACEDIR/protein/XML/purged_prepped_protein.xml.gz"

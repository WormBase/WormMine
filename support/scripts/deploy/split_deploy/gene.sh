#!/bin/bash
# usage: gene.sh [WSnnn]    (settings: see prep_env.sh)
# Gene source: purify, prep, then drop tier3 chr*_pilon genes and genes without species, and write
# gene/gene_ids.txt, the id list every other script uses to remove references to genes that are not loaded.
# Run this before the other scripts.
source "$(dirname "$0")/prep_env.sh"

echo 'gene'
prep_dirs gene
copy_mapping gene gene_mapping.properties
dump Gene \
  | perl "$SCRIPTS/purify_xace.pl" /dev/stdin /dev/stdout \
  | perl "$SCRIPTS/prep_wb-acedb-gene.pl" /dev/stdin /dev/stdout \
  | python3 "$SCRIPTS/prep_gene_ids.py" --ids "$GENE_IDS.new" --dropped "$ACEDIR/gene/dropped_genes.tsv" \
      --stats "$ACEDIR/gene/gene_prep_stats.json" | gz > "$ACEDIR/gene/XML/prepped_gene.xml.gz"
mv "$GENE_IDS.new" "$GENE_IDS"
echo "gene ids: $(wc -l < "$GENE_IDS")"

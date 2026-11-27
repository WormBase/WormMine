#!/bin/bash
# usage: strain.sh [WSnnn]    (settings: see prep_env.sh)
# Strain source: text prep (inline markup such as <delta> stays inside the text value), then drop references to
# genes that the Gene source does not load (7 of 2,132 genes in an eighth of WS298). Run gene.sh first.
source "$(dirname "$0")/prep_env.sh"

echo 'strain'
prep_dirs strain
copy_mapping strain strain_mapping.properties
dump Strain | text_prep \
  | GENE_FILTER_STATS="$ACEDIR/strain/gene_filter_stats.json" drop_gene_refs | gz > "$ACEDIR/strain/XML/prepped_strain.xml.gz"

# Chunks: the loader keeps every loaded object in its heap until the source ends, and 6.1 million allele references
# (1.9 million objects) in one JVM ran out of heap three times. strain_chunks.py splits the file by allele references
# into STRAIN_CHUNKS (default 8) files, one per project.xml source wb-acedb-strain-1 .. -N (src.data.dir
# <datadir>/wormbase-acedb/strain/chunks/<k>). Keep N equal to the number of sources in project.xml.
# It first checks that every prepped record is well-formed and that the record count equals the dump's, and stops otherwise.
python3 -I "$(dirname "$0")/strain_chunks.py" "$ACEDIR/strain" "${STRAIN_CHUNKS:-8}" --expect-records "$(dump Strain | grep -c '^<Strain>')"
# After the load, run_full_build.sh --fail-on-rejects '^wb-acedb-strain-[0-9]+$' stops on a non-empty per-chunk rejects file.

# Shared settings and helpers for the split_deploy prep scripts. Source it, do not run it.
#
#   WBREL      release, first argument of every script (default WS298)
#   SOURCEDIR  AceDB XML dumps, <Class>.xml or <Class>.xml.gz   (default /root/data/acedb_dumps/$WBREL)
#   DATADIR    mine input directory                            (default /root/data/mine_input/datadir$WBREL)
#   INTERMINE  WormMine checkout with the support/ directory   (default /opt/intermine/wormmine)
#
# Order: gene.sh first (it writes gene/gene_ids.txt), then every other script. Scripts that filter gene
# references stop with an error when gene_ids.txt is missing, unless ALLOW_UNFILTERED=1.

set -euo pipefail

WBREL="${1:-${WBREL:-WS298}}"
SOURCEDIR="${SOURCEDIR:-/root/data/acedb_dumps/$WBREL}"
DATADIR="${DATADIR:-/root/data/mine_input/datadir$WBREL}"
INTERMINE="${INTERMINE:-/opt/intermine/wormmine}"

ACEDIR="$DATADIR/wormbase-acedb"
SCRIPTS="$INTERMINE/support/scripts/wb-acedb"
MAPPINGS="$INTERMINE/support/properties_xpath"
GENE_IDS="$ACEDIR/gene/gene_ids.txt"

echo "Release $WBREL"
echo "Dumps   $SOURCEDIR"
echo "Datadir $DATADIR"
echo "Code    $INTERMINE"

# gz < stdin > stdout, parallel when pigz exists
gz() { if command -v pigz >/dev/null 2>&1; then pigz -c; else gzip -c; fi; }

# dump <Class> : the AceDB dump as text on stdout, whether it is stored as .xml or .xml.gz
dump() {
  local base="$SOURCEDIR/$1.xml"
  if [ -f "$base.gz" ]; then zcat "$base.gz"; elif [ -f "$base" ]; then cat "$base"
  else echo "missing dump $base(.gz)" >&2; return 1; fi
}

# prep_dirs <dir> : create <dir>/XML and <dir>/mapping under the datadir
prep_dirs() { mkdir -vp "$ACEDIR/$1/XML" "$ACEDIR/$1/mapping"; }

# copy_mapping <dir> <file>... : copy mapping files from support/properties_xpath
copy_mapping() {
  local dir="$1"; shift
  local f
  for f in "$@"; do
    [ -f "$MAPPINGS/$f" ] || { echo "ERROR: mapping $MAPPINGS/$f not found" >&2; return 1; }
    cp -v "$MAPPINGS/$f" "$ACEDIR/$dir/mapping/"
  done
}

# Ids of tier 3 pilon objects (chrIII_pilon.g6684 and so on). gene.sh does not load their genes, so CDS and
# Protein objects with these ids are dropped, not just stripped of their gene reference.
PILON_ID='chr\w+_pilon\.'
# drop_gene_refs [filter_gene_refs.py options] : stdin to stdout without references to genes that the Gene source
# does not load, whatever the id looks like (WBGene..., tier 3 ids such as CSP29.g10896, other species such as FB:FBgn... or
# HGNC:...; GENE_ID_PATTERN overrides). Extra options go to filter_gene_refs.py (cds.sh and protein.sh pass --drop-objects "$PILON_ID").
drop_gene_refs() {
  if [ ! -s "$GENE_IDS" ]; then
    if [ "${ALLOW_UNFILTERED:-0}" = 1 ]; then
      echo "WARNING: $GENE_IDS missing, gene references not filtered" >&2
      if [ "$#" -gt 0 ]; then python3 "$SCRIPTS/filter_gene_refs.py" "$@"; else cat; fi
      return
    fi
    echo "ERROR: $GENE_IDS missing, run gene.sh first (or set ALLOW_UNFILTERED=1)" >&2; return 1
  fi
  python3 "$SCRIPTS/filter_gene_refs.py" --gene-ids "$GENE_IDS" --id-pattern "${GENE_ID_PATTERN:-\\S+\$}" \
    --stats "${GENE_FILTER_STATS:-/dev/null}" "$@"
}

# text_prep [args] : the dump on stdin, CDATA-wrapped text on stdout (prep_acedb_text.pl works on files)
text_prep() {
  local tmp_in tmp_out
  tmp_in="$(mktemp "${TMPDIR:-/tmp}/prep_in.XXXXXX")"; tmp_out="$(mktemp "${TMPDIR:-/tmp}/prep_out.XXXXXX")"
  cat > "$tmp_in"
  perl "$SCRIPTS/prep_acedb_text.pl" "$@" "$tmp_in" "$tmp_out"
  cat "$tmp_out"
  rm -f "$tmp_in" "$tmp_out"
}

#!/bin/bash
# Self-test for prep_gene_ids.py and filter_gene_refs.py on the fixtures in this directory.
# usage: run_tests.sh      exits non-zero on the first failed check
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

python3 "$here/../prep_gene_ids.py" --ids "$tmp/ids" --dropped "$tmp/dropped" "$here/gene_small.xml" "$tmp/gene_out.xml" 2>/dev/null
[ "$(sort "$tmp/ids" | tr '\n' ' ')" = "WBGene00000001 WBGene00000003 " ] || fail "kept ids: $(cat "$tmp/ids")"
grep -q $'chrIII_pilon.g6684\ttier3 pilon' "$tmp/dropped" || fail "pilon gene not dropped"
grep -q $'WBGene00000002\tno species' "$tmp/dropped" || fail "gene without species not dropped"
grep -q 'WBGene00000099' "$tmp/gene_out.xml" || fail "gene object content changed"

python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" "$here/refs_small.xml" "$tmp/refs_out.xml" 2>/dev/null
for gone in WBGene00000777 WBGene00000888 WBGene00000555 WBGene00000444; do
  ! grep -q "$gone" "$tmp/refs_out.xml" || fail "$gone still referenced"
done
for kept in WBGene00000001 WBGene00000003 WBGene00000999 'Bait'; do
  grep -q "$kept" "$tmp/refs_out.xml" || fail "$kept lost"
done
! grep -q 'Target' "$tmp/refs_out.xml" || fail "children of a removed reference were kept"
# the second Interactor lost its only gene: wrapper and the then empty Interactor are gone, Paper 2 keeps its id line
[ "$(grep -c '<Interactor>' "$tmp/refs_out.xml")" = 1 ] || fail "empty Interactor not pruned"
! grep -q 'Refers_to' <(awk 'BEGIN{RS="";ORS="\n\n"}/WBPaper00000002/' "$tmp/refs_out.xml") || fail "empty Refers_to not pruned"
[ "$(grep -c '^$' "$tmp/refs_out.xml")" = "$(grep -c '^$' "$here/refs_small.xml")" ] || fail "object separation changed"
echo "all checks passed"

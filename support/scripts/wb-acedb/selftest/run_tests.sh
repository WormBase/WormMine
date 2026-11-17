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
# tier 3 pilon objects: dropped whole, so no CDS or Protein link to a pilon gene reaches the converter
for pat in "" "--gene-ids $tmp/ids"; do
  python3 "$here/../filter_gene_refs.py" $pat --drop-objects 'chr\w+_pilon\.' "$here/cds_small.xml" "$tmp/cds_out.xml" 2>/dev/null
  ! grep -q 'pilon' "$tmp/cds_out.xml" || fail "pilon object survived ($pat)"
  [ "$(grep -c '^<CDS>' "$tmp/cds_out.xml")" = 2 ] || fail "expected 2 CDS objects ($pat)"
  grep -q 'WP:CE00001' "$tmp/cds_out.xml" || fail "non-pilon CDS content changed ($pat)"
  [ "$(grep -c "^$" "$tmp/cds_out.xml")" = 2 ] || fail "object separation after a dropped object ($pat)"
done
python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" --drop-objects 'chr\w+_pilon\.' --stats "$tmp/stats.json" "$here/cds_small.xml" /dev/null 2>/dev/null
grep -q '"objects_dropped": 2' "$tmp/stats.json" || fail "objects_dropped: $(cat "$tmp/stats.json")"
# Protein genes: Derived_genes from the Corresponding_CDS objects, one gene once, none for a CDS without a Visible gene
python3 "$here/../add_protein_genes.py" --cds "$here/cds_genes_small.xml" --stats "$tmp/pg_stats.json" "$here/protein_genes_small.xml" "$tmp/pg_out.xml" 2>/dev/null
[ "$(grep -c '<Derived_genes>' "$tmp/pg_out.xml")" = 2 ] || fail "expected 2 proteins with Derived_genes"
[ "$(grep -c 'WBGene00000001' "$tmp/pg_out.xml")" = 2 ] || fail "WBGene00000001 expected for WP:CE00001 and WP:CE00003 only once each"
grep -q 'WBGene00000555' "$tmp/pg_out.xml" || fail "gene of the second CDS missing"
! grep -q 'WBGene00000099' "$tmp/pg_out.xml" || fail "gene tag outside Visible was used"
grep -q '"links": 3' "$tmp/pg_stats.json" || fail "links: $(cat "$tmp/pg_stats.json")"
# the filter then removes genes that are not loaded and keeps the rest
python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" "$tmp/pg_out.xml" "$tmp/pg_filtered.xml" 2>/dev/null
! grep -q 'WBGene00000555' "$tmp/pg_filtered.xml" || fail "unloaded gene survived in Derived_genes"
grep -q 'WBGene00000001' "$tmp/pg_filtered.xml" || fail "loaded gene lost in Derived_genes"
# ids that are not WBGene: kept by the default pattern, removed with the pattern prep_env.sh passes; Historical_gene stays
python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" "$here/refs_nonwb.xml" "$tmp/nonwb_default.xml" 2>/dev/null
grep -q 'CSP29.g10896' "$tmp/nonwb_default.xml" || fail "default pattern should leave non-WBGene ids"
python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" --id-pattern '\S+$' "$here/refs_nonwb.xml" "$tmp/nonwb_all.xml" 2>/dev/null
for gone in CSP29.g10896 HGNC:9508 WBPerson1; do ! grep -q "$gone" "$tmp/nonwb_all.xml" || fail "$gone not removed"; done
grep -q 'WBGene00000001' "$tmp/nonwb_all.xml" || fail "loaded gene lost with the wide pattern"
grep -q 'FB:FBgn0011020' "$tmp/nonwb_all.xml" || fail "Historical_gene reference removed"
echo "all checks passed"

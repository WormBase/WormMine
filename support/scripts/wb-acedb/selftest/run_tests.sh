#!/bin/bash
# Self-test for prep_gene_ids.py, filter_gene_refs.py, prep_person.py, prep_homology_group.py and prep_feature.py on the fixtures in this directory.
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

# Person: public profile only, invalid persons dropped, references to dropped persons removed
python3 "$here/../prep_person.py" --stats "$tmp/person_stats.json" "$here/person_small.xml" "$tmp/person_out.xml" 2>/dev/null
[ "$(grep -c '^<Person>' "$tmp/person_out.xml")" = 2 ] || fail "expected 2 persons"
! grep -q 'WBPerson900003' "$tmp/person_out.xml" || fail "invalid person or a reference to it survived"
for gone in example.org/bio test.person@ old.address@ '<Email>' '<Street_address>' '<Tracking>' '<Comment>' Worked_with '<Supervised>' Curator_confirmed Not_paper Possibly_publishes_as 'Postdoc' '<Phd>'; do
  ! grep -q -- "$gone" "$tmp/person_out.xml" || fail "person data kept: $gone"
done
for kept in 0000-0000-0000-0001 'Example University' Canada https://example.org/lab '<Principal_investigator>' '<Person>WBPerson900002' WBPaper00000001 WBPaper00000002 '<Laboratory>ZZ'; do
  grep -q -- "$kept" "$tmp/person_out.xml" || fail "person data lost: $kept"
done
grep -q '"invalid_dropped": 1' "$tmp/person_stats.json" || fail "person stats: $(cat "$tmp/person_stats.json")"

# Homology_group: CE proteins that are loaded only, groups without one dropped
printf 'CE00001\nCE00003\n' > "$tmp/protein_ids"
python3 "$here/../prep_homology_group.py" --protein-ids "$tmp/protein_ids" --stats "$tmp/hg_stats.json" "$here/homology_group_small.xml" "$tmp/hg_out.xml" 2>/dev/null
[ "$(grep -c '^<Homology_group>' "$tmp/hg_out.xml")" = 1 ] || fail "expected 1 group"
grep -q 'CE00001' "$tmp/hg_out.xml" || fail "loaded CE protein lost"
for gone in CE99999 JA00001 ENSEMBL COG9002 COG9003 COG9004; do ! grep -q "$gone" "$tmp/hg_out.xml" || fail "$gone kept"; done
grep -q '"ce_refs": 3' "$tmp/hg_stats.json" || fail "homology stats: $(cat "$tmp/hg_stats.json")"

# Feature: history features dropped, only the mapped blocks kept; --drop-methods replaces the list
python3 "$here/../prep_feature.py" --stats "$tmp/feat_stats.json" "$here/feature_small.xml" "$tmp/feat_out.xml" 2>/dev/null
[ "$(grep -c '^<Feature>' "$tmp/feat_out.xml")" = 2 ] || fail "expected 2 features"
[ "$(grep -c '^</Feature>' "$tmp/feat_out.xml")" = 2 ] || fail "object closed twice or not at all (blank line inside an object)"
! grep -q 'WBsf900002' "$tmp/feat_out.xml" || fail "history feature kept"
for gone in Flanking SMap Defined_by Remark Transcription_factor acgtacgt 'second paragraph'; do ! grep -q "$gone" "$tmp/feat_out.xml" || fail "feature data kept: $gone"; done
for kept in 'test site' SO:0000409 'Associated_with_gene' 'Bound_by_product_of' WBGene00000001 WBGene00000003 TF_binding_site_region; do grep -q -- "$kept" "$tmp/feat_out.xml" || fail "feature data lost: $kept"; done
grep -q 'SO:0000167' "$tmp/feat_out.xml" && ! grep -q 'SO:0001240' "$tmp/feat_out.xml" || fail "obsolete SO id TSS_region not replaced"
python3 "$here/../prep_feature.py" --drop-methods SL1,history_feature "$here/feature_small.xml" "$tmp/feat_out2.xml" 2>/dev/null
[ "$(grep -c '^<Feature>' "$tmp/feat_out2.xml")" = 1 ] || fail "--drop-methods"
# project.xml: every source property of a local converter reaches a setter (a misspelt one is silently ignored).
# Needs the wormmine-bio-sources checkout: BIO_SOURCES=<dir> (skipped when unset)
if [ -n "${BIO_SOURCES:-}" ]; then
  python3 -I "$here/../../check_project_properties.py" "$here/../../../../project.xml" "$BIO_SOURCES" \
    || fail "project.xml property matches no converter setter"
fi
echo "all checks passed"

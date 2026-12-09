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
grep -q $'VC2010_ceN108_RF01611_980\tjunk id' "$tmp/dropped" || fail "VC2010 gene not dropped"
grep -q $'TmpGeneID_CE.1234\tjunk id' "$tmp/dropped" || fail "TmpGeneID_CE gene not dropped"
! grep -q 'VC2010_\|TmpGeneID_CE' "$tmp/ids" || fail "junk gene id in the id list"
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

# empty <Gene></Gene> elements (Strain Contains blocks) are not references: with the wide pattern they once matched with the id
# '</Gene>' and swallowed the rest of the record (239 truncated Strain records in the rc2 build)
python3 "$here/../filter_gene_refs.py" --gene-ids "$tmp/ids" --id-pattern '\S+$' "$here/refs_empty.xml" "$tmp/empty_out.xml" 2>/dev/null
for kept in '<Gene></Gene>' '<Variation></Variation>' '<Laboratory>KU' 'a remark' 'WBVar00000001' 'second'; do
  grep -q "$kept" "$tmp/empty_out.xml" || fail "empty Gene element swallowed its record: $kept lost"
done
! grep -q 'WBGene00000777' "$tmp/empty_out.xml" || fail "unloaded gene survived next to an empty Gene element"
[ "$(grep -c '^</Strain>' "$tmp/empty_out.xml")" = 2 ] || fail "Strain records not closed"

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
# Protein prep: molecular weight in daltons (WormBase gives kDa), CDS prefix; the nested Protein (homology) is not touched
perl "$here/../prep_wb-acedb-protein.pl" "$here/protein_small.xml" "$tmp/protein_out.xml"
grep -q '<Float>29200$' "$tmp/protein_out.xml" || fail "molecular weight not converted to Da: $(grep -A1 Molecular "$tmp/protein_out.xml" | head -3)"
grep -q '<Float>5000$' "$tmp/protein_out.xml" || fail "integer molecular weight not converted"
grep -q '<Float>5.3$' "$tmp/protein_out.xml" || fail "a Float outside Molecular_weight changed"
grep -q '<CDS>CDS:T01A1.1</CDS>' "$tmp/protein_out.xml" || fail "CDS prefix"

# UniProt canonical protein: the WormBase isoform whose sequence equals the UniProt canonical one (md5, then length)
python3 -I "$here/../../deploy/canonical_proteins.py" "$tmp/canon.tsv" --fasta "$here/canonical_small.fa" --uniprot "$here/canonical_small_uniprot.xml" 2>/dev/null
grep -qx $'P00001\tCE00002\tmd5' "$tmp/canon.tsv" || fail "P00001 canonical is the second isoform: $(cat "$tmp/canon.tsv")"
! grep -q $'P00001\tCE00001' "$tmp/canon.tsv" || fail "first isoform marked canonical"
grep -qx $'P00003\tCE00003\tmd5' "$tmp/canon.tsv" || fail "single protein with identical sequence"
[ "$(wc -l < "$tmp/canon.tsv")" = 2 ] || fail "expected 2 canonical rows: $(cat "$tmp/canon.tsv")"

# Protein.pathways input: accession replaced by every protein that carries it
printf 'P00001\tR-CEL-1\turl\tPathway one\tIEA\tCaenorhabditis elegans\nP00003\tR-CEL-2\turl\tPathway two\tIEA\tCaenorhabditis elegans\nP00001\tR-HSA-1\turl\tHuman\tIEA\tHomo sapiens\nP00009\tR-CEL-3\turl\tGCRP only\tIEA\tCaenorhabditis elegans\n' > "$tmp/u2r.txt"
python3 -I "$here/../../../pubreact/protein_reactome.py" "$tmp/u2r.txt" "$here/protein_small.xml" > "$tmp/p2r.txt" 2>/dev/null
[ "$(cut -f1,2 "$tmp/p2r.txt" | sort | tr '\t\n' '  ')" = "CE00001 R-CEL-1 CE00002 R-CEL-1 CE00003 R-CEL-2 " ] || fail "protein reactome rows: $(cat "$tmp/p2r.txt")"
# Papers without a PMID get the PMID of the cached PubMed record with their DOI (own DOI only, not DOIs of the cited papers,
# and not a PMID that another paper has)
mkdir "$tmp/cache"; gzip -c "$here/pubmed_cache_small.xml" > "$tmp/cache/pubmed_000000.xml.gz"; gzip -c "$here/paper_pmid_small.xml" > "$tmp/paper_in.xml.gz"
python3 -I "$here/../../../pubreact/paper_pmid_from_doi.py" "$tmp/cache" "$tmp/paper_in.xml.gz" "$tmp/paper_out.xml.gz" 2>/dev/null
zcat "$tmp/paper_out.xml.gz" > "$tmp/paper_out.xml"
[ "$(awk 'BEGIN{RS="";ORS="\n\n"} /^<Paper>WBPaper00000001/' "$tmp/paper_out.xml" | grep -c '<Text>10542406</Text>')" = 1 ] || fail "WBPaper00000001 got no PMID"
[ "$(grep -c 'MEDLINE' "$tmp/paper_out.xml")" = 2 ] || fail "expected 2 MEDLINE blocks (one added): $(grep -c MEDLINE "$tmp/paper_out.xml")"
! grep -q '<Text>333</Text>' "$tmp/paper_out.xml" || fail "PMID of a paper that only cites the DOI was used"
[ "$(grep -c '^<Paper>' "$tmp/paper_out.xml")" = 4 ] || fail "paper objects lost"
# IntAct experiments whose paper is given by DOI only: the PMID from the cache, else the title, except for a DOI that a WormBase paper
# has (a WormBase paper of paper_pmid_small.xml has doi 10.1000/cited-only, which the cache holds only as a cited reference; two titles for one Publication abort the integration)
python3 -I "$here/../../../pubreact/intact_doi_pmid.py" "$tmp/cache" "$tmp/paper_in.xml.gz" "$tmp/intact_doi.tsv" "$here/intact_doi_small.xml" 2>/dev/null
grep -qx $'10.1016/s0968-0004(99)01467-x\t10542406\t' "$tmp/intact_doi.tsv" || fail "intact doi in the cache: $(cat "$tmp/intact_doi.tsv")"
grep -qx $'10.1000/nowhere\t\tPaper that is nowhere' "$tmp/intact_doi.tsv" || fail "intact doi title: $(cat "$tmp/intact_doi.tsv")"
grep -qx $'10.1000/cited-only\t\t' "$tmp/intact_doi.tsv" || fail "intact doi of a WormBase paper gets no title: $(cat "$tmp/intact_doi.tsv")"
! grep -q 'has-pubmed-id' "$tmp/intact_doi.tsv" || fail "experiment with a PubMed id listed"
# Panther partner ids rewritten to Alliance primary ids
"$here/../../../alliance/test/test_prepare_panther.sh" >/dev/null || fail "prepare_panther"
# canonical_proteins.py: the default stays the strict rule (the output above does not change when --single-tolerance is not given)
python3 -I "$here/../../deploy/canonical_proteins.py" "$tmp/canon_strict.tsv" --fasta "$here/canonical_small.fa" --uniprot "$here/canonical_small_uniprot.xml" 2>/dev/null
cmp -s "$tmp/canon.tsv" "$tmp/canon_strict.tsv" || fail "canonical_proteins.py default changed"
echo "all checks passed"

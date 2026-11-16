# Alliance 9.2.0 worm subset

Four sources add data from the Alliance of Genome Resources 9.2.0 release for C. elegans (WB, taxon 6239).
The converters are in wormmine-bio-sources (`alliance-orthologs`, `alliance-gene-descriptions`,
`alliance-molecular-interactions`, `alliance-disease`) and are not tied to one organism: project.xml
properties choose the species and the rows.

| Source | Input (after prepare_alliance_data.py) | What it loads | What is left out and why |
|---|---|---|---|
| alliance-orthologs | ORTHOLOGY-ALLIANCE_COMBINED.tsv, 197,256 rows | 165,524 Homologue (source Alliance, algorithms, match / attempted counts, best score flags, one OrthologueEvidence per method) between worm genes and human, mouse, rat, zebrafish, fly, yeast genes, both directions | Xenopus pairs (31,732 rows): not a WormMine organism |
| alliance-gene-descriptions | gene-descriptions.tsv, 49,163 rows | 13,159 genes: GO function / process / component, disease, expression and orthology descriptions | autoDescription and goDescription: same text as Gene.automatedDescription |
| alliance-molecular-interactions | molecular-interactions.tsv, 66,458 rows | 3,391 BioGRID / IntAct physical interactions as flat Interaction items | 63,067 rows with interactionSource wormbase: the WormBase interactions already loaded |
| alliance-disease | disease-alliance.tsv, 41,935 rows | 31,809 DiseaseAnnotation (implicated_via_orthology, biomarker_via_orthology) on 4,488 genes | 4,658 rows with Source WB: WormBase curation, loaded as DiseaseModelAnnotation |

Not ported: alliance-paralogs, alliance-variants, alliance-genetic-interactions, alliance-disease-alleles,
alliance-disease-detail. See `impl/src_alliance.md` for the reasons.

Identifiers: `WB:`, `FB:`, `SGD:` and `ZFIN:` prefixes are stripped (alliance-*_config.properties), `HGNC:`,
`MGI:` and `RGD:` stay, the same forms the Gene.xml stubs and Panther use. The Gene key is primaryIdentifier alone,
as in WormMine, so partner genes merge with the existing ones. SGD genes get taxon 4932 (Alliance says 559292).

`prepare_alliance_data.py <alliance data dir> <out dir>` writes the filtered files;
`../scripts/deploy/split_deploy/alliance.sh` runs it with the datadir layout of the deploy scripts.

`test/` holds RunAlliance.java (the real converter plus a counting ItemWriter), run_alliance_tests.sh and the
results of the last run.

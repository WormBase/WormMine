#!/usr/bin/env python3
"""PMID list for fetch_pubmed.py: every PubMed id of the WormBase papers, plus the ids of the other sources that create
Publication stubs and are given as extra files (BioGRID tab3: column "Publication Source"; IntAct PSI-MI XML: bibref
primaryRef; UniProt XML: citation dbReference type PubMed; InterPro XML: db_xref db PUBMED, about 68,700 PMIDs, the main
source of such stubs; intact_doi_pmid.tsv: column 2). A PMID that is not in the cache leaves the stub Publication that
the source creates without title and abstract.

usage: make_pmid_list.py <Paper.xml.gz> [extra input files ...] > pmids.txt
"""
import gzip, re, sys

ids = set()
PMID = re.compile(r"<Database>MEDLINE\s*<Database_field>PMID\s*<Text>(\d+)")
with gzip.open(sys.argv[1], "rt", encoding="utf-8", errors="replace") as f:
    parts = []
    for line in f:
        if line.startswith("<Paper>"):
            m = PMID.search("".join(parts))
            if m:
                ids.add(m.group(1))
            parts = [line]
        else:
            parts.append(line)
    m = PMID.search("".join(parts))
    if m:
        ids.add(m.group(1))
for path in sys.argv[2:]:
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if path.endswith("intact_doi_pmid.tsv"):
                cols = line.rstrip("\n").split("\t")
                if len(cols) > 1 and cols[1].isdigit():
                    ids.add(cols[1])
            elif path.endswith(".txt"):
                cols = line.rstrip("\n").split("\t")
                if len(cols) > 14 and cols[14].startswith("PUBMED:"):
                    ids.add(cols[14][7:])
            else:
                for m in re.finditer(r'<bibref>\s*<xref>\s*<primaryRef db="pubmed"[^>]*? id="(\d+)"', line):
                    ids.add(m.group(1))
                for m in re.finditer(r'<dbReference type="PubMed" id="(\d+)"', line):
                    ids.add(m.group(1))
                for m in re.finditer(r'<db_xref db="PUBMED" dbkey="(\d+)"', line):
                    ids.add(m.group(1))
print("\n".join(sorted(ids, key=int)))

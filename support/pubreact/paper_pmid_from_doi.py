#!/usr/bin/env python3
"""Gives WormBase papers that have no PMID the PMID of the PubMed record with the same DOI.

WormBase has no PMID for a few papers (WS298: WBPaper00003848, 00005195, 00005510). InterPro and UniProt cite the same
papers by PMID, so the interpro and uniprot-worm sources create a second, PubMed-only Publication (same DOI and title) next
to the WormBase one. With the PMID in the paper both merge on Publication.pubMedId.

The DOI to PMID map comes from the local PubMed cache (pubmed_*.xml.gz of fetch_pubmed.py; it holds every PMID of
InterPro, UniProt, BioGRID and IntAct), no network access. A paper gets a PMID only when
  - its DOI (Name/Text doi10.x, case insensitive) is the DOI of exactly one cached PubMed record, and
  - no WormBase paper has that PMID already (two papers with one PMID would merge into one Publication).
The PMID is written as the DB_info MEDLINE/PMID block that paper_mapping.properties reads (pubMedId), after </Name>.
A paper that has a DB_info without MEDLINE is left alone and counted.

usage: paper_pmid_from_doi.py <pubmed cache dir[:dir...]> <in.xml.gz> <out.xml.gz> [<in2> <out2> ...]
Each input is a Paper dump or the prepped Paper XML (same layout); the same patch is applied to every pair. Statistics
and the papers changed go to stderr.
"""
import glob
import gzip
import os
import re
import sys
from collections import defaultdict

PMID = re.compile(r"<Database>MEDLINE\s*<Database_field>PMID\s*<Text>(\d+)")
DOI_NAME = re.compile(r"<Text>doi(10\.[^<\s]+)</Text>")
ARTICLE_DOI = re.compile(r'<ArticleId IdType="doi">([^<]+)</ArticleId>')
ELOCATION_DOI = re.compile(r'<ELocationID EIdType="doi"[^>]*>([^<]+)</ELocationID>')
BLOCK = ("  <DB_info>\n    <Database>\n      <Database>MEDLINE\n        <Database_field>PMID\n"
         "          <Text>%s</Text>\n        </Database_field>\n      </Database>\n    </Database>\n  </DB_info>\n")


def cache_dois(cache_dir):
    """doi (lower case) -> set of PMIDs, from the PubmedData ArticleIdList of each record"""
    out = defaultdict(set)
    paths = []
    for d in cache_dir.split(":"):
        paths += sorted(glob.glob(os.path.join(d, "pubmed_*.xml.gz")))
    for path in paths:
        with gzip.open(path, "rt", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        for rec in text.split("</PubmedArticle>"):
            m = re.search(r"<PMID[^>]*>(\d+)</PMID>", rec)
            if not m:
                continue
            # the record's own DOIs only: the first ArticleIdList of PubmedData (the ReferenceList that follows
            # holds the ArticleIds of the cited papers) and the ELocationID of the article
            own = rec.split("<PubmedData>", 1)[1].split("</ArticleIdList>", 1)[0] if "<PubmedData>" in rec else ""
            for d in ARTICLE_DOI.findall(own) + ELOCATION_DOI.findall(rec.split("<PubmedData>", 1)[0]):
                out[d.strip().lower()].add(m.group(1))
    return out


def objects(path):
    """yields (is_paper, text) chunks: each <Paper> object, and whatever lies between them"""
    with gzip.open(path, "rt", encoding="utf-8", errors="replace") as fh:
        buf, paper = [], False
        for line in fh:
            if line.startswith("<Paper>"):
                if buf:
                    yield paper, "".join(buf)
                buf, paper = [line], True
            elif paper and line.startswith("</Paper>"):
                buf.append(line)
                yield True, "".join(buf)
                buf, paper = [], False
            else:
                buf.append(line)
        if buf:
            yield paper, "".join(buf)


def main():
    if len(sys.argv) < 4 or len(sys.argv) % 2 != 0:
        sys.exit(__doc__)
    cache, pairs = sys.argv[1], list(zip(sys.argv[2::2], sys.argv[3::2]))
    dois = cache_dois(cache)
    have = set()
    for src, _ in pairs:
        for is_paper, t in objects(src):
            if is_paper:
                m = PMID.search(t)
                if m:
                    have.add(m.group(1))
    for src, dst in pairs:
        n = changed = ambiguous = taken = nodb = 0
        used = set(have)  # PMIDs handed out to this file only: each input pair gets the same patch
        tmp = dst + ".part"
        with gzip.open(tmp, "wt", encoding="utf-8") as out:
            for is_paper, t in objects(src):
                if is_paper and not PMID.search(t):
                    n += 1
                    m = DOI_NAME.search(t)
                    pmids = dois.get(m.group(1).lower(), set()) if m else set()
                    if len(pmids) == 1:
                        pmid = next(iter(pmids))
                        if pmid in used:
                            taken += 1
                        elif "<DB_info>" in t:
                            nodb += 1
                        else:
                            i = t.index("</Name>\n") + len("</Name>\n") if "</Name>\n" in t else -1
                            if i > 0:
                                t = t[:i] + BLOCK % pmid + t[i:]
                                used.add(pmid)
                                changed += 1
                                print("%s: WBPaper %s gets PMID %s" % (os.path.basename(src), t.split("\n", 1)[0][7:], pmid),
                                      file=sys.stderr)
                    elif len(pmids) > 1:
                        ambiguous += 1
                out.write(t)
        os.replace(tmp, dst)
        print("paper_pmid_from_doi: %s: %d papers without PMID, %d got one from the cache DOI map, %d DOI ambiguous, "
              "%d PMID already on another paper, %d with another DB_info" % (os.path.basename(src), n, changed, ambiguous,
                                                                           taken, nodb), file=sys.stderr)


if __name__ == "__main__":
    main()

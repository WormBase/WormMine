#!/usr/bin/env python3
"""PubMed ids and titles for the IntAct experiments whose paper IntAct gives by DOI only.

usage: intact_doi_pmid.py <pubmed cache dir[:dir...]> <Paper dump .xml.gz> <out.tsv> <intact xml ...>

IntAct names the paper of some experiments only by DOI (ids such as "unassigned701" in the bibref; WS298: 8 interactions of
the experiment boxem-2012-1, doi:10.1016/j.cell.2012.11.042). worm-ppi (WormPpiConverter, property ppi.doi.pmid) then makes a
Publication with a DOI and nothing else. This script writes <out.tsv>, one line per such DOI:

    doi (lower case) <tab> PMID <tab> title

  - PMID: the PubMed record with that DOI in the local PubMed cache (pubmed_*.xml.gz of fetch_pubmed.py), when exactly one
    record has it. With DOI_RESOLVE=idconv (network, off by default) the DOIs left over are asked from the NCBI ID Converter
    (https://pmc.ncbi.nlm.nih.gov/tools/idconv/api/v1/articles/, JSON, NCBI_API_KEY and NCBI_EMAIL optional, never printed),
    which knows only papers in PubMed Central. With the PMID the converter uses the PubMed id, so the paper merges with the
    PubMed-keyed Publication and worm-pubmed fills title, abstract and authors (pubreact.sh adds the PMIDs of this file to the
    list that fetch_pubmed.py fetches).
  - title: the experiment's full name (IntAct curates the paper title there), only for a DOI without PMID and only when no
    WormBase paper has that DOI. A WormBase paper with the same DOI merges with the Publication, and two sources that give
    one Publication different titles abort the integration.

Statistics go to stderr.
"""
import glob
import gzip
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from collections import defaultdict
from xml.etree import ElementTree as ET


ARTICLE_DOI = re.compile(r'<ArticleId IdType="doi">([^<]+)</ArticleId>')
ELOCATION_DOI = re.compile(r'<ELocationID EIdType="doi"[^>]*>([^<]+)</ELocationID>')
WB_DOI = re.compile(r"<Text>doi(10\.[^<\s]+)</Text>")


def cache_dois(cache_dirs):
    """doi (lower case) -> set of PMIDs of the cached PubMed records (the record's own DOIs, not those of its references)"""
    out = defaultdict(set)
    paths = []
    for d in cache_dirs.split(":"):
        paths += sorted(glob.glob(os.path.join(d, "pubmed_*.xml.gz")))
    for path in paths:
        with gzip.open(path, "rt", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        for rec in text.split("</PubmedArticle>"):
            m = re.search(r"<PMID[^>]*>(\d+)</PMID>", rec)
            if not m:
                continue
            own = rec.split("<PubmedData>", 1)[1].split("</ArticleIdList>", 1)[0] if "<PubmedData>" in rec else ""
            for d in ARTICLE_DOI.findall(own) + ELOCATION_DOI.findall(rec.split("<PubmedData>", 1)[0]):
                out[d.strip().lower()].add(m.group(1))
    return out


def wormbase_dois(paper_dump):
    dois = set()
    with gzip.open(paper_dump, "rt", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            for m in WB_DOI.finditer(line):
                dois.add(m.group(1).lower())
    return dois


def local(tag):
    return tag.rsplit("}", 1)[-1]


def refs(xref, primary_only):
    """primaryRef and secondaryRefs of an xref element (the same as WormPpiConverter.refs)"""
    out = []
    if xref is None:
        return out
    for e in list(xref):
        if local(e.tag) in ("primaryRef", "secondaryRef"):
            if not primary_only or e.get("refType") == "primary-reference":
                out.append(e)
    return out


def child(e, name):
    if e is None:
        return None
    for c in e:
        if local(c.tag) == name:
            return c
    return None


def experiment_doi(exp):
    """DOI of an experiment whose paper has no PubMed id, the same order as WormPpiConverter.experimentPublication"""
    bib = refs(child(child(exp, "bibref"), "xref"), False)
    own = refs(child(exp, "xref"), True)
    for group in (bib, own):
        for r in group:
            if r.get("db") == "pubmed" and re.fullmatch(r"\d+", r.get("id", "")):
                return None
    for group in (bib, own):
        for r in group:
            if r.get("db") == "doi":
                doi = re.sub(r"(?i)^doi:", "", r.get("id", "").strip())
                if doi.startswith("10."):
                    return doi.lower()
    return None


def intact_dois(paths):
    """doi -> experiment full name (first non-empty)"""
    found = {}
    for path in paths:
        for _, el in ET.iterparse(path, events=("end",)):
            if local(el.tag) != "experimentDescription":
                continue
            doi = experiment_doi(el)
            if doi:
                name = child(child(el, "names"), "fullName")
                title = (name.text or "").strip() if name is not None else ""
                if title or doi not in found:
                    found[doi] = found.get(doi) or title
    return found


def idconv(dois):
    """doi -> PMID through the NCBI ID Converter; only the DOIs it knows"""
    out = {}
    key = os.environ.get("NCBI_API_KEY", "")
    email = os.environ.get("NCBI_EMAIL", "")
    for doi in dois:
        params = {"ids": doi, "format": "json", "tool": "wormmine"}
        if email:
            params["email"] = email
        if key:
            params["api_key"] = key
        url = "https://pmc.ncbi.nlm.nih.gov/tools/idconv/api/v1/articles/?" + urllib.parse.urlencode(params)
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                data = json.loads(r.read().decode("utf-8"))
        except Exception as e:  # network or format problem: the DOI stays unresolved
            print("idconv %s: %s" % (doi, type(e).__name__), file=sys.stderr)
            continue
        for rec in data.get("records", []):
            if rec.get("pmid") and re.fullmatch(r"\d+", str(rec["pmid"])):
                out[doi] = str(rec["pmid"])
    return out


def main(cache, paper_dump, out, intact):
    wanted = intact_dois(intact)
    by_doi = cache_dois(cache)
    wb = wormbase_dois(paper_dump)
    resolved = {}
    for doi in wanted:
        pmids = by_doi.get(doi, set())
        if len(pmids) == 1:
            resolved[doi] = next(iter(pmids))
    left = [d for d in sorted(wanted) if d not in resolved]
    from_idconv = {}
    if left and os.environ.get("DOI_RESOLVE") == "idconv":
        from_idconv = idconv(left)
        resolved.update(from_idconv)
    with open(out, "w", encoding="utf-8") as fh:
        for doi in sorted(wanted):
            title = ""
            if doi not in resolved and doi not in wb:
                title = wanted[doi].replace("\t", " ").replace("\n", " ")
            fh.write("%s\t%s\t%s\n" % (doi, resolved.get(doi, ""), title))
    print("intact_doi_pmid: %d DOI-only experiment papers, %d resolved from the PubMed cache, %d by idconv, %d with a title, "
          "%d left bare (%d are DOIs of WormBase papers)"
          % (len(wanted), len(resolved) - len(from_idconv), len(from_idconv),
             sum(1 for d in wanted if d not in resolved and d not in wb and wanted[d]),
             sum(1 for d in wanted if d not in resolved and (d in wb or not wanted[d])),
             sum(1 for d in wanted if d not in resolved and d in wb)), file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:])

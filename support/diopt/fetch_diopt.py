#!/usr/bin/env python3
"""Fetch DIOPT orthologs of the C. elegans protein-coding genes from the public DIOPT REST API.

usage: fetch_diopt.py <entrez ids file> <out.jsonl> [workers=2] [delay seconds=0.3]

The DIOPT site offers no bulk file; its documented API (https://www.flyrnai.org/tools/diopt/web/api) answers one gene
per request. The API serves the DIOPT version 9 dataset (9.1); the "v10" path answers "Version not suppported".
One request per Entrez gene id, target species all, filter none. Resumable: ids already in out.jsonl are skipped.
The entrez id list: NCBI gene_info rows of taxon 6239 with type_of_gene protein-coding (19,983 in the 2026-11 copy).
Keep the rate low (2 workers, 0.3 s pause each: about 3 genes per second, 2 hours for the whole list).
"""
import json
import os
import sys
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

URL = "https://www.flyrnai.org/tools/diopt/web/diopt_api/v9/get_orthologs_from_entrez/6239/%s/all/none"
KEEP = ("geneid", "species_id", "symbol", "species_specific_geneid", "species_specific_geneid_type", "score",
        "max_score", "best_score", "best_score_rev", "confidence", "methods")


def main(argv):
    ids = [line.strip() for line in open(argv[1]) if line.strip()]
    out = argv[2]
    workers = int(argv[3]) if len(argv) > 3 else 2
    delay = float(argv[4]) if len(argv) > 4 else 0.3
    done = set()
    if os.path.exists(out):
        for line in open(out):
            try:
                done.add(json.loads(line)["q"])
            except ValueError:
                pass
    todo = [i for i in ids if i not in done]
    lock = threading.Lock()
    fh = open(out, "a")

    def fetch(gene):
        d = {"error": "none"}
        for attempt in range(5):
            try:
                req = urllib.request.Request(URL % gene, headers={
                    "User-Agent": "WormMine-DIOPT-loader/1.0 (bulk ortholog import, polite rate)"})
                with urllib.request.urlopen(req, timeout=90) as response:
                    d = json.loads(response.read())
                break
            except Exception as e:  # network or JSON error: retry with a growing pause
                d = {"error": str(e)}
                time.sleep(5 * (attempt + 1))
        time.sleep(delay)
        if "error" in d:
            sys.stderr.write("FAIL %s %s\n" % (gene, d["error"]))
            return
        details = d.get("search_details", {})
        g = (details.get("gene_details") or [{}])[0]
        results = d.get("results")
        res = results.get(gene, {}) if isinstance(results, dict) else {}
        rec = {"q": gene, "wb": g.get("species_specific_geneid"), "sym": g.get("symbol"),
               "ver": details.get("diopt_version"), "orth": [{k: v.get(k) for k in KEEP} for v in res.values()]}
        with lock:
            fh.write(json.dumps(rec) + "\n")
            fh.flush()

    with ThreadPoolExecutor(workers) as ex:
        list(ex.map(fetch, todo))


if __name__ == "__main__":
    main(sys.argv)

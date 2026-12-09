#!/usr/bin/env python3
"""DIOPT orthologs of C. elegans genes (fetch_diopt.py output) in the column layout of the Alliance orthology file,
the input of the alliance-orthologs converter (project.xml source diopt-orthologs, alliance.source=DIOPT).

    prepare_diopt_data.py <diopt.jsonl> <alliance-genes.tsv> <out dir> [partner taxa, default 9606 10090 10116 7955 7227 4932]

Output: <out dir>/ORTHOLOGY-DIOPT.tsv (both directions: worm gene first, then the partner gene first with the two
best-score flags swapped) and <out dir>/prepare_diopt.log (counts).

Identifiers are written as Alliance curies (WB:WBGene..., HGNC:5, MGI:96433, RGD:2003, ZFIN:ZDB-..., FB:FBgn..., SGD:S...);
the converter strips WB, FB, SGD, ZFIN like for the Alliance file, so the partner genes are the ones Panther and Alliance
use. DIOPT names each gene with its species-specific id (HGNC number, MGI number, RGD number, ZFIN, FlyBase, SGD,
WormBase). A row whose species-specific id is "-" or is not a gene of the Alliance gene table is resolved through the
NCBI Gene id (alliance-genes.tsv crossrefs NCBI_Gene:n); a row that cannot be resolved is dropped and counted.

DIOPT_MIN_SCORE=<n> (environment, default 1 = every pair) drops the pairs with fewer than n supporting methods unless
the pair is the best match in either direction (DIOPT's own "exclude low score" filters work the same way). Score 1
pairs are 63% of the worm pairs (single-method eggNOG / Compara / OrthoDB hits).

The DIOPT rank (confidence: high / moderate / low) is not written: Homologue has no field for it. It follows from the
stored fields (see impl/src_diopt.md); the script checks that rule against the API's own value and logs the result.
"""
import ast
import json
import os
import sys
from collections import Counter

PREFIX = {"HGNC": "HGNC:", "MGI": "MGI:", "RGD": "RGD:", "ZFIN": "ZFIN:", "FlyBase": "FB:", "SGD": "SGD:"}
TAXON_NAME = {"6239": "Caenorhabditis elegans", "9606": "Homo sapiens", "10090": "Mus musculus",
              "10116": "Rattus norvegicus", "7955": "Danio rerio", "7227": "Drosophila melanogaster",
              "4932": "Saccharomyces cerevisiae"}
# Alliance taxon of the species (SGD is the S288C strain taxon in the Alliance files); the converter remaps it to 4932
ALLIANCE_TAXON = {"4932": "559292"}
HEADER = ["Gene1ID", "Gene1Symbol", "Gene1SpeciesTaxonID", "Gene1SpeciesName", "Gene2ID", "Gene2Symbol",
          "Gene2SpeciesTaxonID", "Gene2SpeciesName", "Algorithms", "AlgorithmsMatch", "OutOfAlgorithms",
          "IsBestScore", "IsBestRevScore"]


def derived_rank(match, best_fwd, best_rev):
    """DIOPT documentation (version 5.2.1, April 2016): high = best both ways and score >= 2; moderate = best in
    one direction and score >= 2, or score >= 4; low = all others."""
    if best_fwd and best_rev and match >= 2:
        return "high"
    if ((best_fwd or best_rev) and match >= 2) or match >= 4:
        return "moderate"
    return "low"


def load_gene_table(path):
    """primary ids by taxon and NCBI Gene id: {(taxon, ncbi id): [primary ids]}; set of primary ids."""
    primary = set()
    by_ncbi = {}
    header = None
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("#"):
                continue
            cols = line.rstrip("\n").split("\t")
            if header is None:
                header = cols
                i_id, i_x, i_sp = cols.index("primaryIdentifier"), cols.index("crossrefs"), cols.index("species")
                continue
            if len(cols) <= max(i_id, i_x, i_sp):
                continue
            gid = cols[i_id]
            primary.add(gid)
            taxon = cols[i_sp].replace("NCBITaxon:", "")
            if taxon == "559292":
                taxon = "4932"
            try:
                refs = ast.literal_eval(cols[i_x]) if cols[i_x].startswith("[") and '"' in cols[i_x] else \
                    [r.strip() for r in cols[i_x].strip("[]").split(",")]
            except (ValueError, SyntaxError):
                refs = [r.strip() for r in cols[i_x].strip("[]").split(",")]
            for ref in refs:
                if ref.startswith("NCBI_Gene:"):
                    by_ncbi.setdefault((taxon, ref[len("NCBI_Gene:"):]), []).append(gid)
    return primary, by_ncbi


def known_mine_ids():
    """Optional DIOPT_KNOWN_IDS=<file>: gene primaryIdentifiers the mine already has (one per line), accepted as
    partner ids although the Alliance gene table lacks them (an id from DIOPT that Panther or another source loaded)."""
    path = os.environ.get("DIOPT_KNOWN_IDS")
    if not path:
        return set()
    return {line.strip() for line in open(path, encoding="utf-8") if line.strip()}


def mine_form(curie):
    for p in ("WB:", "FB:", "SGD:", "ZFIN:"):
        if curie.startswith(p):
            return curie[len(p):]
    return curie


def main(argv):
    src, genes_file, out_dir = argv[1], argv[2], argv[3]
    known = known_mine_ids()
    min_score = int(os.environ.get("DIOPT_MIN_SCORE", "1"))
    partners = set(argv[4].split()) if len(argv) > 4 else {"9606", "10090", "10116", "7955", "7227", "4932"}
    os.makedirs(out_dir, exist_ok=True)
    primary, by_ncbi = load_gene_table(genes_file)
    stats = Counter()
    rank_check = Counter()
    seen = set()
    rows = []
    versions = set()
    for line in open(src, encoding="utf-8"):
        rec = json.loads(line)
        versions.add(str(rec.get("ver")))
        stats["worm genes queried"] += 1
        worm = "WB:" + rec["wb"] if rec.get("wb", "-") not in (None, "-") else None
        if worm is None or worm not in primary:
            hit = by_ncbi.get(("6239", rec["q"]), [])
            worm = hit[0] if len(hit) == 1 else None
        if worm is None:
            stats["worm genes without a WormBase id"] += 1
            continue
        if rec["orth"]:
            stats["worm genes with orthologs (any species)"] += 1
        for o in rec["orth"]:
            taxon = str(o["species_id"])
            if taxon not in partners:
                stats["rows other species (%s) dropped" % o["species_id"]] += 1
                continue
            sid = o["species_specific_geneid"]
            partner = None
            if sid not in (None, "-", "") and o["species_specific_geneid_type"] in PREFIX:
                cand = PREFIX[o["species_specific_geneid_type"]] + str(sid)
                if cand in primary:
                    partner = cand
                elif mine_form(cand) in known:
                    partner = cand
                    stats["partner id not in the Alliance gene table but already a gene of the mine"] += 1
            if partner is None:
                hit = by_ncbi.get((taxon, str(o["geneid"])), [])
                if len(hit) == 1:
                    partner = hit[0]
                    stats["partner resolved through the NCBI Gene id"] += 1
            if partner is None:
                stats["rows dropped: partner not in the Alliance gene table (%s)" % taxon] += 1
                continue
            if (worm, partner) in seen:
                stats["rows dropped: duplicate pair"] += 1
                continue
            seen.add((worm, partner))
            fwd = o["best_score"] == "Yes"
            rev = o["best_score_rev"] == "Yes"
            match, out_of = int(o["score"]), int(o["max_score"])
            conf = o.get("confidence")
            rank_check["%s == derived" % conf if conf == derived_rank(match, fwd, rev)
                       else "%s != derived %s" % (conf, derived_rank(match, fwd, rev))] += 1
            if match < min_score and not (fwd or rev):
                stats["rows dropped: score below DIOPT_MIN_SCORE and not a best match"] += 1
                seen.discard((worm, partner))
                continue
            algos = "|".join(o["methods"])
            t = ALLIANCE_TAXON.get(taxon, taxon)
            wsym = rec.get("sym") or ""
            psym = o.get("symbol") or ""
            yn = lambda b: "Yes" if b else "No"
            common = (algos, str(match), str(out_of))
            rows.append([worm, wsym, "NCBITaxon:6239", TAXON_NAME["6239"], partner, psym, "NCBITaxon:" + t,
                         TAXON_NAME[taxon], *common, yn(fwd), yn(rev)])
            rows.append([partner, psym, "NCBITaxon:" + t, TAXON_NAME[taxon], worm, wsym, "NCBITaxon:6239",
                         TAXON_NAME["6239"], *common, yn(rev), yn(fwd)])
            stats["pairs kept (taxon %s)" % taxon] += 1
    with open(os.path.join(out_dir, "ORTHOLOGY-DIOPT.tsv"), "w", encoding="utf-8") as out:
        out.write("# DIOPT orthology of C. elegans genes, DIOPT version %s, DRSC, https://www.flyrnai.org/diopt\n"
                  % "/".join(sorted(versions)))
        out.write("# Generated by prepare_diopt_data.py from the DIOPT REST API (fetch_diopt.py); both directions,\n")
        out.write("# columns as ORTHOLOGY-ALLIANCE_COMBINED.tsv (Algorithms: DIOPT method names; OutOfAlgorithms: DIOPT max score).\n")
        out.write("\t".join(HEADER) + "\n")
        for row in rows:
            out.write("\t".join(row) + "\n")
    with open(os.path.join(out_dir, "prepare_diopt.log"), "w") as log:
        log.write("DIOPT versions %s\n" % sorted(versions))
        for k in sorted(stats):
            log.write("%-70s %d\n" % (k, stats[k]))
        log.write("rows written (both directions) %d\n" % len(rows))
        for k in sorted(rank_check):
            log.write("rank check %-40s %d\n" % (k, rank_check[k]))
    print(open(os.path.join(out_dir, "prepare_diopt.log")).read())


if __name__ == "__main__":
    main(sys.argv)

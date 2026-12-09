#!/usr/bin/env python3
"""Rewrites the partner gene ids of Panther RefGenomeOrthologs to Alliance primary ids.

    prepare_panther.py <RefGenomeOrthologs[.gz]> <alliance-genes.tsv> <output file> [report file]

Panther names some partner genes by an Ensembl id with a version (DANRE|Ensembl=ENSDARG00000099322.2, HUMAN|Ensembl=
ENSG00000282837.4), by a zgc name (DANRE|Gene_ORFName=zgc=110292) or by an id that the Alliance has since merged into
another gene (RAT|RGD=15003464, DROME|FlyBase=FBgn0001226). The Panther source of the mine cannot turn those into the id
that the Alliance orthology uses, so they became partner genes of their own, without symbol (build 3: 37 ENSDARG, 2 zgc, 2
ENSG, 10 RGD, 6 FBgn). This script rewrites the id of the column that is not CAEEL to the Alliance primary id of the same
gene, in the form the Panther converter turns into the primaryIdentifier of the mine (HGNC=5465 -> HGNC:5465, MGI=MGI=101757,
RGD=2003 -> RGD:2003, ZFIN=ZDB-GENE-..., FlyBase=FBgn..., SGD=S...), so the Panther and the Alliance homologues share one
partner Gene (alliance-gene-symbols then gives it the symbol).

A Panther id is looked up in api/alliance-genes.tsv, restricted to the taxon of the species of the row:
  1. it is an Alliance primary id: unchanged;
  2. it is the secondaryIdentifier, a synonym or a cross reference of exactly one gene (merged or renamed id): that gene;
  3. Ensembl: the cross reference ENSEMBL:<id without version> of exactly one gene;
  4. zgc=<n>: the synonym zgc:<n> of exactly one gene.
Rows that match none (or more than one gene) are written unchanged and listed in the report. Species other than human, mouse,
rat, zebrafish, fly and yeast, and ids of the form Gene=<symbol>, are left alone.

Rows whose C. elegans side is a bare ORF name (CAEEL|Gene_ORFName=CELE_Y42G9A.6, CAEEL|Gene_ORFName=F55A11.4) are dropped:
Panther names those genes by locus, not by WBGene id, so they became stub Gene objects (22 CELE_*, 2 bare loci, 273
Homologue rows each way in the rc2 build) that merge with no WormBase gene and carry no symbol. The remaining C. elegans
rows (CAEEL|WormBase=WBGene..., CAEEL|EnsemblGenome=WBGene...) are kept.
"""
import gzip
import re
import sys
from collections import defaultdict

# Panther species code -> (taxon curie in alliance-genes.tsv, Panther db name of the species' own gene ids)
SPECIES = {
    "HUMAN": ("NCBITaxon:9606", "HGNC"),
    "MOUSE": ("NCBITaxon:10090", "MGI"),
    "RAT": ("NCBITaxon:10116", "RGD"),
    "DANRE": ("NCBITaxon:7955", "ZFIN"),
    "DROME": ("NCBITaxon:7227", "FlyBase"),
    "YEAST": ("NCBITaxon:559292", "SGD"),
}
# Alliance curie prefix of the primary id of each species
CURIE_PREFIX = {"HUMAN": "HGNC:", "MOUSE": "MGI:", "RAT": "RGD:", "DANRE": "ZFIN:", "DROME": "FB:", "YEAST": "SGD:"}
TAXON_NAME = {v[0]: k for k, v in SPECIES.items()}


def opener(path):
    return gzip.open(path, "rt", encoding="utf-8") if path.endswith(".gz") else open(path, encoding="utf-8")


def split_list(text):
    text = text.strip()
    if text.startswith("["):
        text = text[1:-1]
    return [t.strip() for t in text.split(",") if t.strip()]


def load_alliance(path):
    """primary[species] = set of curies, secondary[species][curie] = {primary}, ensembl[species][id] = {primary},
    zgc[n] = {primary} (zebrafish)"""
    primary = defaultdict(set)
    secondary = defaultdict(lambda: defaultdict(set))
    ensembl = defaultdict(lambda: defaultdict(set))
    zgc = defaultdict(set)
    header = None
    with opener(path) as f:
        for line in f:
            if line.startswith("#"):
                continue
            c = line.rstrip("\n").split("\t")
            if header is None:
                header = c
                continue
            if len(c) < 9 or c[8] not in TAXON_NAME:
                continue
            sp = TAXON_NAME[c[8]]
            pid = c[0]
            if not pid.startswith(CURIE_PREFIX[sp]):
                continue
            primary[sp].add(pid)
            if c[1] and c[1] != pid:
                secondary[sp][c[1]].add(pid)
            for x in split_list(c[3]):
                if x.startswith("ENSEMBL:"):
                    ensembl[sp][x[8:].split(".")[0]].add(pid)
            # merged ids are also listed among the synonyms and cross references (FB:FBgn0025628 on FB:FBgn0289578)
            for x in split_list(c[2]) + split_list(c[3]):
                if x.startswith(CURIE_PREFIX[sp]) and x != pid:
                    secondary[sp][x].add(pid)
            if sp == "DANRE":
                for s in split_list(c[2]):
                    if s.startswith("zgc:"):
                        zgc[s[4:]].add(pid)
    return primary, secondary, ensembl, zgc


def field_to_curie(sp, db, value):
    """Alliance curie that a Panther id stands for, or None when the id is not of the species' own database"""
    if db != SPECIES[sp][1]:
        return None
    if sp == "MOUSE":
        return "MGI:" + value.replace("MGI=", "")
    return CURIE_PREFIX[sp] + value


def curie_to_field(sp, curie):
    value = curie[len(CURIE_PREFIX[sp]):]
    db = SPECIES[sp][1]
    if sp == "MOUSE":
        return "MGI=MGI=" + value
    return "%s=%s" % (db, value)


def pick(ids):
    return next(iter(ids)) if len(ids) == 1 else None


def rewrite(column, tables, stats, unresolved):
    fields = column.split("|")
    sp = fields[0]
    if sp not in SPECIES or len(fields) < 2 or "=" not in fields[1]:
        return column
    primary, secondary, ensembl, zgc = tables
    db, _, value = fields[1].partition("=")
    curie = field_to_curie(sp, db, value)
    new = None
    how = None
    if curie is not None:
        if curie in primary[sp]:
            stats["unchanged"] += 1
            return column
        new = pick(secondary[sp].get(curie, ()))
        how = "secondary id"
    elif db == "Ensembl":
        new = pick(ensembl[sp].get(value.split(".")[0], ()))
        how = "Ensembl"
    elif db == "Gene_ORFName" and sp == "DANRE" and value.startswith("zgc="):
        new = pick(zgc.get(value[4:], ()))
        how = "zgc"
    else:
        return column
    if new is None:
        stats["unresolved " + db] += 1
        unresolved.add((sp, db, value))
        return column
    stats["%s -> primary (%s)" % (db, how)] += 1
    fields[1] = curie_to_field(sp, new)
    return "|".join(fields)


def main(panther, genes, out, report=None):
    tables = load_alliance(genes)
    stats = defaultdict(int)
    unresolved = set()
    changed = {}
    dropped = 0
    with opener(panther) as fin, open(out, "w", encoding="utf-8") as fout:
        for line in fin:
            c = line.rstrip("\n").split("\t")
            if any(col.startswith("CAEEL|Gene_ORFName=") for col in c[:2]):
                dropped += 1
                continue
            if len(c) >= 2 and (c[0].startswith("CAEEL|") != c[1].startswith("CAEEL|")):
                for i in (0, 1):
                    if not c[i].startswith("CAEEL|"):
                        new = rewrite(c[i], tables, stats, unresolved)
                        if new != c[i]:
                            changed[c[i].split("|UniProtKB")[0]] = new.split("|UniProtKB")[0]
                        c[i] = new
            fout.write("\t".join(c) + "\n")
    print("prepare_panther: %d distinct ids rewritten, %d ids unresolved, %d rows with a bare C. elegans ORF name dropped"
          % (len(changed), len(unresolved), dropped), file=sys.stderr)
    for k in sorted(stats):
        print("  %-40s %9d rows" % (k, stats[k]), file=sys.stderr)
    if report:
        with open(report, "w", encoding="utf-8") as f:
            for old, new in sorted(changed.items()):
                f.write("rewritten\t%s\t%s\n" % (old, new))
            for sp, db, value in sorted(unresolved):
                f.write("unresolved\t%s|%s=%s\n" % (sp, db, value))


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    main(*sys.argv[1:])

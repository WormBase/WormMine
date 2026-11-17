#!/usr/bin/env python3
"""Worm subset of the Alliance 9.2.0 release files for the alliance-* sources of WormMine.

Keeps each file's leading comment block and column header unchanged and keeps only the data rows that
mention a WormBase gene. Identifiers are not rewritten: the converters strip the WB: prefix themselves (alliance-*_config.properties).

    prepare_alliance_data.py <alliance data dir> <output dir> [curie prefix [taxon curie]]
    PANTHER_FILE=<RefGenomeOrthologs> prepare_alliance_data.py ...    (optional, may be .gz; a set but missing file is an error)

Defaults: prefix WB, taxon NCBITaxon:6239. The Alliance data dir holds fms/ and api/ as fetched for
AllianceMine (agr_intermine_builder/docker/alliancemine/data).

Row rule per file (0-based tab columns):
  ORTHOLOGY-ALLIANCE_COMBINED.tsv  Gene1ID (0) or Gene2ID (4) starts with the prefix (the file lists every pair in both
                                   directions; alliance-orthologs stores both: mine gene to partner and the reverse)
  gene-descriptions.tsv            geneId (0) starts with the prefix
  disease-alliance.tsv             Taxon (0) equals the taxon

Also writes alliance-gene-symbols.tsv (input of the alliance-gene-symbols source): the rows of api/alliance-genes.tsv
(primaryIdentifier, symbol, species, ...) of the other species' genes the mine will hold, that is the partner genes of
the orthology output and, when PANTHER_FILE is set, the HGNC:, MGI:, RGD:, FlyBase, SGD and ZFIN genes of that Panther
RefGenomeOrthologs file. Ids are compared in the form the mine uses (FB:, SGD:, ZFIN: removed).
"""
import gzip
import os
import sys

# input path -> (output name, columns that carry a gene id, or None to test the taxon in column 0)
FILES = {
    "fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv": ("ORTHOLOGY-ALLIANCE_COMBINED.tsv", (0, 4)),
    "api/gene-descriptions.tsv": ("gene-descriptions.tsv", (0,)),
    "api/disease-alliance.tsv": ("disease-alliance.tsv", None),
}


def keep(cols, id_columns, prefix, taxon):
    if id_columns is None:
        return cols[0] == taxon
    return any(len(cols) > i and cols[i].startswith(prefix + ":") for i in id_columns)


DROPPED = ("WB:", "FB:", "SGD:", "ZFIN:")


def mine_id(curie):
    for p in DROPPED:
        if curie.startswith(p):
            return curie[len(p):]
    return curie


def orthology_partner_ids(path, prefix):
    """Partner ids of the written orthology file (the gene that does not carry the mine's prefix)."""
    ids = set()
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or line.startswith("Gene1ID"):
                continue
            c = line.split("\t")
            if len(c) > 4:
                for i in (c[0], c[4]):
                    if not i.startswith(prefix + ":"):
                        ids.add(mine_id(i))
    return ids


def panther_partner_ids(path):
    """Gene ids of the non-worm column of Panther RefGenomeOrthologs, in the primaryIdentifier form of the mine."""
    forms = {"HGNC": lambda v: "HGNC:" + v, "MGI": lambda v: "MGI:" + v.replace("MGI=", ""),
             "RGD": lambda v: "RGD:" + v, "FlyBase": lambda v: v, "SGD": lambda v: v, "ZFIN": lambda v: v}
    ids = set()
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8") as f:
        for line in f:
            columns = line.split("\t")[:2]
            # Panther loads only the pairs that have a worm gene (panther.organisms=6239): the partner is the other column.
            if len(columns) < 2 or not any(c.startswith("CAEEL|") for c in columns):
                continue
            for column in columns:
                fields = column.split("|")
                if fields[0] == "CAEEL" or len(fields) < 2 or "=" not in fields[1]:
                    continue
                db, _, value = fields[1].partition("=")
                if db in forms:
                    ids.add(forms[db](value))
    return ids


def write_gene_symbols(src_dir, out_dir, wanted):
    kept = total = 0
    seen_header = False
    with open(os.path.join(src_dir, "api/alliance-genes.tsv"), encoding="utf-8") as fin, \
            open(os.path.join(out_dir, "alliance-gene-symbols.tsv"), "w", encoding="utf-8") as fout:
        for line in fin:
            if line.startswith("#") or not seen_header:
                if not line.startswith("#"):
                    seen_header = True
                fout.write(line)
                continue
            total += 1
            if mine_id(line.split("\t", 1)[0]) in wanted:
                fout.write(line)
                kept += 1
    print("%-34s %9d of %9d rows" % ("alliance-gene-symbols.tsv", kept, total))


def main(src_dir, out_dir, prefix="WB", taxon="NCBITaxon:6239"):
    os.makedirs(out_dir, exist_ok=True)
    for src_name, (out_name, id_columns) in FILES.items():
        kept = total = 0
        seen_header = False
        with open(os.path.join(src_dir, src_name), encoding="utf-8") as fin, \
                open(os.path.join(out_dir, out_name), "w", encoding="utf-8") as fout:
            for line in fin:
                if line.startswith("#") or not seen_header:
                    if not line.startswith("#"):
                        seen_header = True
                    fout.write(line)
                    continue
                total += 1
                if keep(line.rstrip("\n").split("\t"), id_columns, prefix, taxon):
                    fout.write(line)
                    kept += 1
        print("%-34s %9d of %9d rows" % (out_name, kept, total))
    wanted = orthology_partner_ids(os.path.join(out_dir, "ORTHOLOGY-ALLIANCE_COMBINED.tsv"), prefix)
    panther = os.environ.get("PANTHER_FILE")
    if panther and not os.path.exists(panther):
        sys.exit("PANTHER_FILE %s does not exist: the Panther partner genes would get no symbol "
                 "(unset PANTHER_FILE to skip them on purpose)" % panther)
    if panther:
        wanted |= panther_partner_ids(panther)
    else:
        print("PANTHER_FILE not set: Panther partner genes get no symbol from alliance-gene-symbols")
    write_gene_symbols(src_dir, out_dir, wanted)


if __name__ == "__main__":
    if len(sys.argv) < 3 or len(sys.argv) > 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])

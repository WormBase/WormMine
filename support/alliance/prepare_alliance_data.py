#!/usr/bin/env python3
"""Worm subset of the Alliance 9.2.0 release files for the alliance-* sources of WormMine.

Keeps each file's leading comment block and column header unchanged and keeps only the data rows that
mention a WormBase gene. Identifiers are not rewritten: the converters strip the WB:, FB:, SGD: and
ZFIN: prefixes themselves (alliance-*_config.properties).

    prepare_alliance_data.py <alliance data dir> <output dir> [curie prefix [taxon curie]]

Defaults: prefix WB, taxon NCBITaxon:6239. The Alliance data dir holds fms/ and api/ as fetched for
AllianceMine (agr_intermine_builder/docker/alliancemine/data).

Row rule per file (0-based tab columns):
  ORTHOLOGY-ALLIANCE_COMBINED.tsv  Gene1ID (0) or Gene2ID (4) starts with the prefix
  molecular-interactions.tsv       geneId (0) or partnerGeneId (3) starts with the prefix
  gene-descriptions.tsv            geneId (0) starts with the prefix
  disease-alliance.tsv             Taxon (0) equals the taxon
"""
import os
import sys

# input path -> (output name, columns that carry a gene id, or None to test the taxon in column 0)
FILES = {
    "fms/ORTHOLOGY-ALLIANCE_COMBINED.tsv": ("ORTHOLOGY-ALLIANCE_COMBINED.tsv", (0, 4)),
    "api/molecular-interactions.tsv": ("molecular-interactions.tsv", (0, 3)),
    "api/gene-descriptions.tsv": ("gene-descriptions.tsv", (0,)),
    "api/disease-alliance.tsv": ("disease-alliance.tsv", None),
}


def keep(cols, id_columns, prefix, taxon):
    if id_columns is None:
        return cols[0] == taxon
    return any(len(cols) > i and cols[i].startswith(prefix + ":") for i in id_columns)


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


if __name__ == "__main__":
    if len(sys.argv) < 3 or len(sys.argv) > 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])

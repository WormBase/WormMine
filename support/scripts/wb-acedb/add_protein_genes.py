#!/usr/bin/env python3
"""Give each Protein object the genes of its Corresponding_CDS objects.

usage: add_protein_genes.py --cds prepped_CDS.xml[.gz] [--stats stats.json] [in.xml [out.xml]]

The AceDB Protein dump has no gene link, only <Corresponding_CDS><CDS>CDS:id</CDS>. The CDS dump has
<Visible><Gene><Gene>WBGene...</Gene></Gene>. The converter cannot set a reference on an object other than the
one it reads, so Gene.proteins / Protein.genes stayed empty. This script reads the prepped CDS file (after the
gene filter, so only genes the Gene source loads, and without pilon objects), maps CDS id to gene, and writes
after each </Corresponding_CDS> of a Protein object

    <Derived_genes>
      <Gene>WBGene...</Gene>
    </Derived_genes>

protein_mapping.properties reads it as genes.primaryIdentifier. Run it before the gene filter of protein.sh.
Stdlib only; "-" or no argument means stdin or stdout.
"""
import argparse
import gzip
import json
import re
import sys

CDS_START = re.compile(r'^<CDS>(\S.*?)\s*$')
GENE_REF = re.compile(r'^\s+<Gene>\s*(WBGene\d+)\s*</Gene>\s*$')
PROTEIN_START = re.compile(r'^<Protein>')
CORR_OPEN = re.compile(r'^(\s*)<Corresponding_CDS>\s*$')
CORR_CLOSE = re.compile(r'^(\s*)</Corresponding_CDS>\s*$')
CDS_REF = re.compile(r'^\s*<CDS>\s*(?:CDS:)?(\S.*?)\s*</CDS>\s*$')


def open_text(path, mode):
    if path in (None, '-'):
        return sys.stdin if mode == 'r' else sys.stdout
    if path.endswith('.gz'):
        return gzip.open(path, mode + 't', encoding='utf-8')
    return open(path, mode, encoding='utf-8')


def load_cds_genes(path):
    """CDS id -> first gene under Visible"""
    genes = {}
    current = None
    in_visible = False
    with open_text(path, 'r') as handle:
        for line in handle:
            m = CDS_START.match(line)
            if m:
                current, in_visible = m.group(1), False
                continue
            if current is None:
                continue
            if line.startswith('  <Visible>'):
                in_visible = True
            elif line.startswith('  </Visible>'):
                in_visible = False
            elif in_visible and current not in genes:
                g = GENE_REF.match(line)
                if g:
                    genes[current] = g.group(1)
    return genes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cds', required=True)
    ap.add_argument('--stats')
    ap.add_argument('infile', nargs='?')
    ap.add_argument('outfile', nargs='?')
    args = ap.parse_args()
    cds_gene = load_cds_genes(args.cds)
    stats = {'cds_with_gene': len(cds_gene), 'proteins': 0, 'proteins_with_gene': 0, 'links': 0}
    collecting = False
    cds_ids = []
    with open_text(args.infile, 'r') as src, open_text(args.outfile, 'w') as out:
        for line in src:
            if PROTEIN_START.match(line):
                stats['proteins'] += 1
            out.write(line)
            if CORR_OPEN.match(line):
                collecting, cds_ids = True, []
            elif collecting:
                m = CORR_CLOSE.match(line)
                if m:
                    collecting = False
                    genes = []
                    for cid in cds_ids:
                        g = cds_gene.get(cid)
                        if g and g not in genes:
                            genes.append(g)
                    if genes:
                        ind = m.group(1)
                        out.write('%s<Derived_genes>\n' % ind)
                        for g in genes:
                            out.write('%s  <Gene>%s</Gene>\n' % (ind, g))
                        out.write('%s</Derived_genes>\n' % ind)
                        stats['proteins_with_gene'] += 1
                        stats['links'] += len(genes)
                else:
                    c = CDS_REF.match(line)
                    if c:
                        cds_ids.append(c.group(1))
    if args.stats:
        with open(args.stats, 'w') as h:
            json.dump(stats, h)
    print(json.dumps(stats), file=sys.stderr)


if __name__ == '__main__':
    main()

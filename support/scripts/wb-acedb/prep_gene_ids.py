#!/usr/bin/env python3
"""Build the Gene id list and drop the Gene objects that must not be loaded.

usage: prep_gene_ids.py --ids gene_ids.txt [--dropped dropped_genes.tsv] [in.xml[.gz] [out.xml[.gz]]]

in:   prepped Gene source (wormbase-acedb/gene/XML/prepped_gene.xml.gz), objects separated by blank lines
out:  the same objects without
        * tier3 scaffold genes named chr<roman>_pilon.g<N> (about 21,000; C. elegans pilon-polished
          scaffolds from a tier3 stub import that carry no WBGene id and no curation),
        * junk C. elegans genes VC2010_* (1,287, Million Mutation Project call ids) and TmpGeneID_CE.* (41): top-level
          objects of the WS298 Gene.xml that nothing refers to and that production never loaded, and
        * objects with no Identity/Species/Species (the mapping sets organism.name from it; such a
          gene would load without an organism).
ids:  one primary identifier per line for every object that stays in the output. The ids are the filter
      for filter_gene_refs.py, which removes references to genes outside this list from the other sources.
dropped: "id<TAB>reason" for every dropped object.

Stdlib only; gzip by file extension; "-" or no argument means stdin or stdout.
"""
import argparse
import gzip
import json
import re
import sys

PILON = re.compile(rb'^chr\w+_pilon\.g\d+$')
JUNK = re.compile(rb'^(VC2010_|TmpGeneID_CE\.)')
SPECIES = re.compile(rb'^ {6}<Species>([^<]+)</Species>\s*$')


def open_in(path):
    if path in (None, '-'):
        return sys.stdin.buffer
    return gzip.open(path, 'rb') if path.endswith('.gz') else open(path, 'rb')


def open_out(path):
    if path in (None, '-'):
        return sys.stdout.buffer
    return gzip.open(path, 'wb', compresslevel=6) if path.endswith('.gz') else open(path, 'wb')


def classify(lines):
    """Return (id, drop_reason or None) for one Gene object (list of byte lines)."""
    first = lines[0]
    if not first.startswith(b'<Gene>'):
        return None, 'not a Gene object'
    gene_id = first[len(b'<Gene>'):].strip()
    if PILON.match(gene_id):
        return gene_id, 'tier3 pilon'
    if JUNK.match(gene_id):
        return gene_id, 'junk id'
    in_identity = False
    for line in lines[1:]:
        if line.startswith(b'  <Identity>'):
            in_identity = True
        elif in_identity:
            if line.startswith(b'  </Identity>'):
                break
            m = SPECIES.match(line)
            if m:
                return gene_id, None
    return gene_id, 'no species'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--ids', required=True, help='write the kept gene ids here')
    ap.add_argument('--dropped', help='write dropped ids and the reason here')
    ap.add_argument('--stats', help='write statistics (JSON) here')
    ap.add_argument('infile', nargs='?')
    ap.add_argument('outfile', nargs='?')
    args = ap.parse_args()

    src, dst = open_in(args.infile), open_out(args.outfile)
    ids_out = open(args.ids, 'wb')
    dropped_out = open(args.dropped, 'w') if args.dropped else None
    stats = {'objects': 0, 'kept': 0, 'dropped_tier3_pilon': 0, 'dropped_no_species': 0, 'dropped_junk_id': 0, 'duplicate_ids': 0}
    seen = set()

    def finish(lines):
        stats['objects'] += 1
        gene_id, reason = classify(lines)
        if reason is None:
            if gene_id in seen:
                stats['duplicate_ids'] += 1      # kept: the converter merges objects by key
            else:
                seen.add(gene_id)
                ids_out.write(gene_id + b'\n')
            dst.write(b'\n'.join(lines) + b'\n\n')
            stats['kept'] += 1
            return
        if reason == 'tier3 pilon':
            stats['dropped_tier3_pilon'] += 1
        elif reason == 'junk id':
            stats['dropped_junk_id'] += 1
        elif reason == 'no species':
            stats['dropped_no_species'] += 1
        if dropped_out:
            dropped_out.write('%s\t%s\n' % (gene_id.decode('utf-8', 'replace'), reason))

    obj = []
    for raw in src:
        line = raw.rstrip(b'\r\n')
        if line.strip() == b'':
            if obj:
                finish(obj)
                obj = []
        else:
            obj.append(line)
    if obj:
        finish(obj)

    ids_out.close()
    if dropped_out:
        dropped_out.close()
    if dst is not sys.stdout.buffer:
        dst.close()
    text = json.dumps(stats, sort_keys=True)
    print(text, file=sys.stderr)
    if args.stats:
        with open(args.stats, 'w') as handle:
            handle.write(text + '\n')


if __name__ == '__main__':
    main()

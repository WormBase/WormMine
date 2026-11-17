#!/usr/bin/env python3
"""Cut the WormBase Feature dump down to the Feature items worth loading.

usage: prep_feature.py [--drop-methods M1,M2] [--stats stats.json] [in.xml[.gz] [out.xml[.gz]]]

Feature (WS298: 948,106 objects, 2.3 GB of XML text) is read by the Feature source, class Feature extends SequenceFeature.
This filter

  * drops the history features: Method history_feature (67,058) and history (3). They are retired features that point
    to their successors; nothing links to them. --drop-methods replaces the list (comma separated Method values, for
    example to leave out the RNA-seq defined SL1, SL2, polyA_site, transcription_end_site, TSS_region and
    DNaseI_hypersensitive_site features, which are 83 percent of the objects);
  * replaces the SO id SO:0001240 (TSS_region, merged into promoter SO:0000167 in the current so.obo) by SO:0000167;
  * drops everything the mapping does not read. The flanking sequences (Sequence_details/Flanking_sequences, 98.6 percent
    of the objects), the source locations (tile-relative, no Chromosome reference), the 2.3 million Defined_by_analysis ids
    and the remarks (83.7 percent are the same sentence about RNA-seq reads) never reach the converter or the database.

Kept per object: Name, Visible (Description, SO_term), Method, Origin (Species), Score, Bound_by_product_of,
Associations/Associated_with_gene. Objects are written in input order. Stdlib only; gzip by file extension.
"""
import argparse
import gzip
import json
import re
import sys

TOP = re.compile(r'^  <(\w+)>')
SUB = re.compile(r'^    <(\w+)>')
OBJ = re.compile(r'^<Feature>(\S+)')
METHOD = re.compile(r'^    <Method>\s*(\S+?)\s*</Method>')
KEEP_TOP = {'Name', 'Visible', 'Method', 'Origin', 'Score', 'Bound_by_product_of'}
KEEP_SUB = {('Associations', 'Associated_with_gene')}
DEFAULT_DROP = 'history_feature,history'
# SO terms that WS298 uses and the current so.obo has made obsolete, with the term they were merged into. The OBO source
# does not load obsolete terms, so a Feature would otherwise point to an SOTerm that has no name or ontology.
# SO:0001240 TSS_region: "Merged into promoter (SO:0000167) on 11 Feb 2021" (73,499 features).
SO_REPLACE = {'SO:0001240': 'SO:0000167'}
SO_LINE = re.compile(r'^(\s+<SO_term>)\s*(SO:\d+)\s*(</SO_term>)$')


def open_in(path):
    if path in (None, '-'):
        return sys.stdin
    return gzip.open(path, 'rt', encoding='utf-8') if path.endswith('.gz') else open(path, encoding='utf-8')


def open_out(path):
    if path in (None, '-'):
        return sys.stdout
    return gzip.open(path, 'wt', encoding='utf-8') if path.endswith('.gz') else open(path, 'w', encoding='utf-8')


def objects(handle, tag):
    """Objects of the dump as lists of lines, from the <tag> line at column 0 to the matching </tag>. A blank line inside an
    object (a Remark text with a paragraph break, WBsf034309) does not end it; blank lines are dropped."""
    start, end = '<%s>' % tag, '</%s>' % tag
    block = None
    for line in handle:
        line = line.rstrip('\n')
        if block is None:
            if line.startswith(start):
                block = [line]
            continue
        if line.startswith(start):  # the previous object was never closed
            yield block + [end]
            block = [line]
        elif line.strip() == '':
            continue
        else:
            block.append(line)
            if line == end:
                yield block
                block = None
    if block:
        yield block + [end]


def reduce_object(block):
    """returns (method, kept lines)"""
    method = None
    out = [block[0]]
    top = sub = None
    for line in block[1:-1]:
        indent = len(line) - len(line.lstrip(' '))
        if indent == 2:
            m = TOP.match(line)
            if m:
                top, sub = m.group(1), None
            if top in KEEP_TOP or top in {t for t, _ in KEEP_SUB}:
                out.append(line)
            continue
        if top == 'Method':
            m = METHOD.match(line)
            if m:
                method = m.group(1)
        if top in KEEP_TOP:
            m = SO_LINE.match(line)
            if m and m.group(2) in SO_REPLACE:
                line = m.group(1) + SO_REPLACE[m.group(2)] + m.group(3)
            out.append(line)
            continue
        if indent == 4:
            m = SUB.match(line)
            if m:
                sub = m.group(1)
        if (top, sub) in KEEP_SUB:
            out.append(line)
    out.append(block[-1])
    return method, out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--drop-methods', default=DEFAULT_DROP)
    ap.add_argument('--stats')
    ap.add_argument('src', nargs='?', default='-')
    ap.add_argument('dst', nargs='?', default='-')
    args = ap.parse_args()
    drop = {m for m in args.drop_methods.split(',') if m}
    stats = {'objects': 0, 'written': 0, 'dropped_by_method': {}, 'no_method': 0}
    with open_in(args.src) as src, open_out(args.dst) as out:
        for block in objects(src, 'Feature'):
            process(block, drop, stats, out)
    if args.stats:
        with open(args.stats, 'w') as handle:
            json.dump(stats, handle, sort_keys=True)
    print(json.dumps(stats, sort_keys=True), file=sys.stderr)


def process(block, drop, stats, out):
    if not OBJ.match(block[0]):
        return
    stats['objects'] += 1
    method, lines = reduce_object(block)
    if method is None:
        stats['no_method'] += 1
    if method in drop:
        stats['dropped_by_method'][method] = stats['dropped_by_method'].get(method, 0) + 1
        return
    out.write('\n'.join(lines) + '\n\n')
    stats['written'] += 1


if __name__ == '__main__':
    main()

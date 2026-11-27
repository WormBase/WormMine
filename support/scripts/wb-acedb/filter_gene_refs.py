#!/usr/bin/env python3
"""Remove references to genes that the Gene source does not load.

usage: filter_gene_refs.py [--gene-ids gene_ids.txt] [--drop-objects REGEX] [--stats stats.json] [in.xml[.gz] [out.xml[.gz]]]

Reads a prepped AceDB XML file (objects separated by blank lines, one tag per line) and drops every
<Gene>WBGene...</Gene> reference whose id is not in gene_ids.txt (written by prep_gene_ids.py).
Without the filter, the converter creates a Gene item for each such id, and that item has no organism
(the Gene source never loads it), which leaves organism-less Gene rows and dangling links:

    Interaction 74 ids, Expr_pattern 118, Paper 10, Operon 16, Transcript 7, Gene_class 6,
    Construct 6, Disease_model_annotation 3, Expression_cluster 1.

Rules
  * Only indented <Gene> elements are touched. The object start line (<Gene>WBGene1 at column 0) is not.
  * An element is a reference when its text is an id matching --id-pattern (default WBGene\\d+; split_deploy/prep_env.sh
    passes \\S+$, so tier 3 ids such as CSP29.g10896 and other-species ids such as FB:FBgn0011020 or HGNC:9508, which the
    Gene source never loads, go as well: 27 Paper, 5 Expression_cluster and 2 Disease_model_annotation ids in the
    scratch subset). Both
    forms are handled: <Gene>ID</Gene> on one line, and <Gene>ID with child tags up to the matching
    </Gene> at the same indent (evidence, Interactor_type, ...). The children go with the reference.
  * References under Historical_gene are kept. They hold the name of a dead gene as note text
    (Construct.historicalGeneNote), not a link.
  * A parent element left empty by a removal (<Interactor_overlapping_gene></Interactor_overlapping_gene>
    spread over two lines) is removed as well, and so on upward.
  * Objects are never dropped, only the references, with one exception: --drop-objects REGEX drops every
    object whose id (the text after the class tag on its first line) matches REGEX. cds.sh and protein.sh use
    it with the tier 3 pattern chr*_pilon.*, so no CDS or Protein of a pilon gene is loaded. Without it the
    CDS keeps its object and loses only the gene reference, and its Protein and Transcript links would create
    items that nothing else loads. Lines that mention <Gene>WBGene but do not fit
    either form are kept and counted as "unhandled" in the statistics.

Stdlib only; reads and writes gzip by file extension; "-" or no argument means stdin or stdout.
"""
import argparse
import gzip
import json
import re
import sys

OPEN_ONLY = re.compile(rb'^(\s*)<([A-Za-z_]\w*)>\s*$')
CLOSE = re.compile(rb'^(\s*)</([A-Za-z_]\w*)>\s*$')
LEAF_OR_OPEN = re.compile(rb'^(\s*)<([A-Za-z_]\w*)>(.*)$')
# the id must not start with '<': with the wide id pattern an empty <Gene></Gene> would otherwise match with the id
# '</Gene>' and swallow every line up to the next closing Gene tag (63,900 Strain records, 239 truncated)
GENE_REF = re.compile(rb'^(\s+)<Gene>\s*([^\s<][^<]*?)\s*(</Gene>)?\s*$')
OBJECT_START = re.compile(rb'^<[A-Za-z_]\w*>(.*)$')
SKIP_PARENTS = {b'Historical_gene'}


def open_in(path):
    if path in (None, '-'):
        return sys.stdin.buffer
    return gzip.open(path, 'rb') if path.endswith('.gz') else open(path, 'rb')


def open_out(path):
    if path in (None, '-'):
        return sys.stdout.buffer
    return gzip.open(path, 'wb', compresslevel=6) if path.endswith('.gz') else open(path, 'wb')


def load_ids(path):
    with open(path, 'rb') as handle:
        ids = {line.strip() for line in handle if line.strip()}
    if not ids:
        sys.exit('%s: no gene ids' % path)
    return ids


def indent_of(line):
    return len(line) - len(line.lstrip())


class Filter:
    def __init__(self, ids, id_pattern, drop_pattern=None):
        self.ids = ids
        self.drop_re = re.compile(drop_pattern.encode()) if drop_pattern else None
        self.id_re = re.compile(id_pattern.encode())
        self.stats = {'objects': 0, 'objects_changed': 0, 'gene_refs': 0, 'removed': 0,
                      'objects_dropped': 0, 'kept_historical': 0, 'pruned_wrappers': 0, 'unhandled': 0}
        self.removed_ids = {}

    def is_dropped(self, lines):
        if self.drop_re is None:
            return False
        head = OBJECT_START.match(lines[0])
        return bool(head and self.drop_re.match(head.group(1).strip()))

    def process_object(self, lines):
        """lines: the object, without the trailing blank line. Returns the filtered lines."""
        self.stats['objects'] += 1
        out = []
        stack = []            # (indent, tag) of open-only lines that were emitted and are still open
        prune = False         # the previous action removed a child
        changed = False
        i, n = 0, len(lines)
        while i < n:
            line = lines[i]
            m = GENE_REF.match(line) if i > 0 else None
            if m:
                ind = len(m.group(1))
                gene_id = m.group(2)
                while stack and stack[-1][0] >= ind:
                    stack.pop()
                under_historical = any(tag in SKIP_PARENTS for _, tag in stack)
                if self.id_re.match(gene_id):
                    self.stats['gene_refs'] += 1
                    if under_historical:
                        self.stats['kept_historical'] += 1
                    elif self.ids is not None and gene_id not in self.ids:
                        # drop the element: one line, or everything up to the closing tag at this indent
                        if m.group(3) is None:
                            j = i + 1
                            while j < n and not (CLOSE.match(lines[j]) and indent_of(lines[j]) == ind):
                                j += 1
                            i = j
                        i += 1
                        self.stats['removed'] += 1
                        self.removed_ids[gene_id] = self.removed_ids.get(gene_id, 0) + 1
                        prune = True
                        changed = True
                        continue
                out.append(line)
                if m.group(3) is None:
                    stack.append((ind, b'Gene'))
                prune = False
                i += 1
                continue

            c = CLOSE.match(line)
            if c and prune and out:
                prev = OPEN_ONLY.match(out[-1])
                if prev and prev.group(2) == c.group(2) and len(prev.group(1)) == len(c.group(1)):
                    out.pop()
                    if stack and stack[-1][1] == c.group(2):
                        stack.pop()
                    self.stats['pruned_wrappers'] += 1
                    i += 1
                    continue
            prune = False

            if c:
                ind = len(c.group(1))
                while stack and stack[-1][0] >= ind:
                    stack.pop()
            else:
                o = LEAF_OR_OPEN.match(line)
                if o:
                    ind = len(o.group(1))
                    while stack and stack[-1][0] >= ind:
                        stack.pop()
                    if OPEN_ONLY.match(line) or (b'</' not in o.group(3)):
                        stack.append((ind, o.group(2)))
                    if b'<Gene>WBGene' in line and i > 0:
                        self.stats['unhandled'] += 1
            out.append(line)
            i += 1
        if changed:
            self.stats['objects_changed'] += 1
        return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--gene-ids', help='file with one Gene id per line; without it no gene reference is removed (only --drop-objects acts)')
    ap.add_argument('--id-pattern', default=r'WBGene\d+$', help='regex an element text must match to count as a gene reference')
    ap.add_argument('--drop-objects', metavar='REGEX',
                    help='drop whole objects whose id matches this regex (matched from the start), e.g. "chr\\w+_pilon\\."')
    ap.add_argument('--stats', help='write statistics (JSON) here; they are always printed to stderr')
    ap.add_argument('--removed-ids', help='write "id<TAB>count" of removed references here')
    ap.add_argument('infile', nargs='?')
    ap.add_argument('outfile', nargs='?')
    args = ap.parse_args()

    if not args.gene_ids and not args.drop_objects:
        ap.error('--gene-ids or --drop-objects is required')
    flt = Filter(load_ids(args.gene_ids) if args.gene_ids else None, args.id_pattern, args.drop_objects)
    src, dst = open_in(args.infile), open_out(args.outfile)
    def emit(obj):
        if flt.is_dropped(obj):
            flt.stats['objects'] += 1
            flt.stats['objects_dropped'] += 1
            return False
        dst.write(b'\n'.join(flt.process_object(obj)))
        dst.write(b'\n')
        return True

    obj = []
    for raw in src:
        line = raw.rstrip(b'\r\n')
        if line.strip() == b'':
            if obj:
                kept = emit(obj)
                obj = []
                if kept:
                    dst.write(b'\n')
            else:
                dst.write(b'\n')
        else:
            obj.append(line)
    if obj:
        emit(obj)
    if dst is not sys.stdout.buffer:
        dst.close()

    flt.stats['distinct_removed_ids'] = len(flt.removed_ids)
    text = json.dumps(flt.stats, sort_keys=True)
    print(text, file=sys.stderr)
    if args.stats:
        with open(args.stats, 'w') as handle:
            handle.write(text + '\n')
    if args.removed_ids:
        with open(args.removed_ids, 'w') as handle:
            for gene_id, count in sorted(flt.removed_ids.items()):
                handle.write('%s\t%d\n' % (gene_id.decode(), count))


if __name__ == '__main__':
    main()

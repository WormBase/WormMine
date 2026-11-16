#!/usr/bin/env python3
"""Keep the homology groups that have a C. elegans protein the Protein source loads, and only those protein references.

usage: prep_homology_group.py --protein-ids ids.txt [--stats stats.json] [in.xml[.gz] [out.xml[.gz]]]

Homology_group (WS298: 69,297 eggNOG, COG and OrthoMCL groups, 292,058 protein members of many species) is read
by the HomologyGroup source, which links a group to Protein items through HomologyGroup.proteins. A member that the
Protein source does not load would become an empty Protein stub, and members of other species (ENSEMBL:..., FLYBASE:...)
never resolve, so:

  * Protein references are kept only when the id starts with CE and is in --protein-ids (the C. elegans proteins of
    the Protein input, one id per line). WS298: 37,542 CE references, 29,876 resolve.
  * A group left without a protein is dropped (WS298: 17,348 groups have a CE member, 15,539 keep one).

Stdlib only; gzip by file extension.
"""
import argparse
import gzip
import json
import re
import sys

PROTEIN = re.compile(r'^(\s+)<Protein>\s*(\S+?)\s*</Protein>\s*$')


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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--protein-ids', required=True)
    ap.add_argument('--stats')
    ap.add_argument('src', nargs='?', default='-')
    ap.add_argument('dst', nargs='?', default='-')
    args = ap.parse_args()
    with open(args.protein_ids, encoding='utf-8') as handle:
        loaded = {line.strip() for line in handle if line.strip()}
    if not loaded:
        sys.exit('ERROR: %s has no ids' % args.protein_ids)
    stats = dict(objects=0, with_ce_member=0, written=0, ce_refs=0, kept_refs=0, other_refs_removed=0)
    with open_in(args.src) as src, open_out(args.dst) as out:
        for block in objects(src, 'Homology_group'):
            stats['objects'] += 1
            kept, lines, ce_seen = 0, [], False
            for line in block:
                m = PROTEIN.match(line)
                if m and m.group(1) == '    ':
                    pid = m.group(2)
                    if pid.startswith('CE'):
                        ce_seen = True
                        stats['ce_refs'] += 1
                        if pid in loaded:
                            kept += 1
                            stats['kept_refs'] += 1
                            lines.append(line)
                    else:
                        stats['other_refs_removed'] += 1
                    continue
                lines.append(line)
            if ce_seen:
                stats['with_ce_member'] += 1
            if not kept:
                continue
            out.write('\n'.join(lines) + '\n\n')
            stats['written'] += 1
    if args.stats:
        with open(args.stats, 'w') as handle:
            json.dump(stats, handle, sort_keys=True)
    print(json.dumps(stats, sort_keys=True), file=sys.stderr)


if __name__ == '__main__':
    main()

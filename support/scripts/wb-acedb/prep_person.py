#!/usr/bin/env python3
"""Reduce the WormBase Person dump to the public research profile and drop invalid persons.

usage: prep_person.py [--stats stats.json] Person.xml[.gz] [out.xml[.gz]]     (out: "-" or none = stdout)

Input is the AceDB XML dump (objects separated by blank lines, one tag per line). The input must be a file: the
valid person ids are collected in a first pass so that Supervised_by references to persons that are not loaded
(invalid shells, 502 in WS298) are removed in the second.

Kept, per object (everything else is removed, it never reaches the converter or the database):
  DB_info                   ORCID
  Name                      standard, full, first, last and alternative names
  Laboratory                current laboratories
  Principal_investigator    marker tag
  Address/Institution, Address/Country, Address/Web_page (a URL that contains an '@' is dropped)
  Lineage/Supervised_by     the supervisor's id only (the Phd/Postdoc/... dates below it are cut)
  Publication/Paper         the WBPaper ids only (Curator_confirmed and Inferred_automatically notes are cut)
  Tracking/Status           read to find invalid persons, then removed with the rest of Tracking

Removed on purpose (personal data and noise): Address/Email, Street_address, Old_address, Tracking (contact attempts,
old e-mail addresses, left-the-field notes), Comment, Lineage/Worked_with (170k co-author pairs) and Lineage/Supervised
(the reverse of Supervised_by), Publication/Not_paper, Possibly_publishes_as, CGC_representative_for, Old_laboratory.

Objects with Tracking/Status/Invalid are dropped. Wrappers left empty are removed. Stdlib only.
"""
import argparse
import gzip
import json
import re
import sys

TOP = re.compile(r'^  <(\w+)>')
SUB = re.compile(r'^    <(\w+)>')
OBJ = re.compile(r'^<Person>(\S+)')
PERSON_REF = re.compile(r'^(\s+)<Person>\s*(\S+?)\s*(</Person>)?\s*$')

KEEP_TOP = {'DB_info', 'Name', 'Laboratory', 'Principal_investigator'}
KEEP_SUB = {('Address', 'Institution'), ('Address', 'Country'), ('Address', 'Web_page'),
            ('Lineage', 'Supervised_by'), ('Publication', 'Paper')}
# deepest indent kept below a sub-block: the id line of Supervised_by/Person and Publication/Paper/Paper
MAX_INDENT = {('Lineage', 'Supervised_by'): 6, ('Publication', 'Paper'): 6}


def open_in(path):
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


def is_invalid(block):
    return any(l.strip().startswith('<Invalid>') for l in block)


def drop_empty_wrappers(lines):
    changed = True
    while changed:
        changed = False
        out = []
        for line in lines:
            m = re.match(r'^(\s*)</(\w+)>$', line)
            if m and out and out[-1] == '%s<%s>' % (m.group(1), m.group(2)):
                out.pop()
                changed = True
            else:
                out.append(line)
        lines = out
    return lines


def reduce_object(block, valid):
    out = [block[0]]
    top = sub = None
    skip_close = None  # indent of a Person closing line to drop (its opening line was removed)
    for line in block[1:-1]:
        indent = len(line) - len(line.lstrip(' '))
        stripped = line.strip()
        if indent == 2:
            m = TOP.match(line)
            if m:
                top, sub = m.group(1), None
            keep = top in KEEP_TOP or top in {t for t, _ in KEEP_SUB}
            if keep:
                out.append(line)
            continue
        if top in KEEP_TOP:
            out.append(line)
            continue
        if indent == 4:
            m = SUB.match(line)
            if m:
                sub = m.group(1)
            if (top, sub) in KEEP_SUB:
                out.append(line)
            continue
        if (top, sub) not in KEEP_SUB or indent > MAX_INDENT.get((top, sub), 99):
            continue
        if (top, sub) == ('Address', 'Web_page') and '@' in line:
            continue  # a URL that carries an e-mail address (14 in WS298)
        if top == 'Lineage':
            if skip_close is not None and stripped == '</Person>' and indent == skip_close:
                skip_close = None
                continue
            m = PERSON_REF.match(line)
            if m and m.group(2) not in valid:
                if not m.group(3):
                    skip_close = indent
                continue
        out.append(line)
    out.append(block[-1])
    return drop_empty_wrappers(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--stats')
    ap.add_argument('src')
    ap.add_argument('dst', nargs='?', default='-')
    args = ap.parse_args()

    valid = set()
    total = 0
    with open_in(args.src) as handle:
        for block in objects(handle, 'Person'):
            m = OBJ.match(block[0])
            if m:
                total += 1
                if not is_invalid(block):
                    valid.add(m.group(1))
    stats = {'objects': total, 'valid': len(valid), 'invalid_dropped': total - len(valid)}
    written = 0
    with open_in(args.src) as handle, open_out(args.dst) as out:
        for block in objects(handle, 'Person'):
            m = OBJ.match(block[0])
            if not m or m.group(1) not in valid:
                continue
            out.write('\n'.join(reduce_object(block, valid)) + '\n\n')
            written += 1
    stats['written'] = written
    if args.stats:
        with open(args.stats, 'w') as handle:
            json.dump(stats, handle, sort_keys=True)
    print(json.dumps(stats, sort_keys=True), file=sys.stderr)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Add the representative's name to each Laboratory object.

usage: prep_laboratory_names.py --person Person.xml[.gz] [in.xml[.gz] [out.xml[.gz]]]

The Laboratory dump holds only the WBPerson id of the representative:

    <Representative>
      <Person>WBPerson759</Person>

The mapping (laboratory_mapping.properties, key "representative") reads the name from the XML, so this step
writes it into the element, taking Standard_name/Person_name from the Person dump:

      <Person>WBPerson759<Name>Adam Antebi</Name></Person>

Run it on the output of prep_acedb_text.pl. Representatives without a Standard_name keep their bare id and
are counted on stderr.
Stdlib only.
"""
import argparse
import gzip
import html
import re
import sys
from xml.sax.saxutils import escape


def open_in(path):
    if path in (None, '-'):
        return sys.stdin
    if path.endswith('.gz'):
        return gzip.open(path, 'rt', encoding='utf-8')
    return open(path, encoding='utf-8')


def open_out(path):
    if path in (None, '-'):
        return sys.stdout
    if path.endswith('.gz'):
        return gzip.open(path, 'wt', encoding='utf-8')
    return open(path, 'w', encoding='utf-8')


PERSON_NAME = re.compile(r'<Person_name>(.*?)</Person_name>')
REP_PERSON = re.compile(r'^(\s*)<Person>(WBPerson\d+)</Person>\s*$')


def load_names(person_file):
    """WBPerson id -> Standard_name text, from the first Person_name of the Standard_name block."""
    names = {}
    current = None
    in_standard = False
    with open_in(person_file) as handle:
        for line in handle:
            if line.startswith('<Person>'):
                current = line[len('<Person>'):].strip()
                in_standard = False
            elif line.startswith('  <Name>'):
                pass
            elif line.startswith('    <Standard_name>'):
                in_standard = True
            elif in_standard:
                match = PERSON_NAME.search(line)
                if match and current:
                    names[current] = html.unescape(match.group(1))
                    in_standard = False
                elif line.lstrip().startswith('</Standard_name>'):
                    in_standard = False
    return names


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--person', required=True, help='Person.xml[.gz] AceDB dump')
    ap.add_argument('infile', nargs='?')
    ap.add_argument('outfile', nargs='?')
    args = ap.parse_args()

    names = load_names(args.person)
    if not names:
        sys.exit('%s: no Standard_name found' % args.person)
    added = missing = objects = 0
    in_representative = False
    with open_in(args.infile) as src, open_out(args.outfile) as dst:
        for line in src:
            if line.startswith('<Laboratory>'):
                objects += 1
            if '<Representative>' in line:
                in_representative = True
            elif '</Representative>' in line:
                in_representative = False
            match = REP_PERSON.match(line) if in_representative else None
            if match:
                name = names.get(match.group(2))
                if name is None:
                    missing += 1
                else:
                    line = '%s<Person>%s<Name>%s</Name></Person>\n' % (match.group(1), match.group(2), escape(name))
                    added += 1
            dst.write(line)
    print('laboratories %d, person names loaded %d, representatives named %d, without name %d'
          % (objects, len(names), added, missing), file=sys.stderr)


if __name__ == '__main__':
    main()

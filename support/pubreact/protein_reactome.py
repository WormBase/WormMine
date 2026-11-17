#!/usr/bin/env python3
"""
usage: protein_reactome.py UniProt2Reactome_All_Levels.txt Protein.xml.gz > Protein2Reactome_All_Levels.txt

Makes the input of the second worm-reactome source (reactome.id.type = protein), which fills Protein.pathways.
Reactome annotates UniProt accessions; WormBase proteins carry the accession of their UniProt entry (DB_info
UniProt / UniProtAcc of the Protein dump, the Protein.primaryAccession of the mine). Each C. elegans row of
UniProt2Reactome is written once per WormBase protein that carries the accession, with the protein id in the first
column; the other columns are unchanged. All isoforms that share an accession get the pathways: Reactome annotates
the accession, and no coordinates are involved. Rows of accessions no WormBase protein carries are dropped.
Statistics go to stderr.
"""
import gzip
import re
import sys
from collections import defaultdict


def accession_map(dump):
    """protein id -> accession from the acedb XML dump (indented tag/Text layout)"""
    opener = gzip.open if dump.endswith('.gz') else open
    acc = defaultdict(set)
    pid = None
    in_uniprot = False
    expect = 0
    with opener(dump, 'rt', errors='replace') as fh:
        for line in fh:
            if line.startswith('<Protein>'):
                pid = line[len('<Protein>'):].strip()
                in_uniprot = False
                continue
            s = line.strip()
            if s == '<Database>UniProt':
                in_uniprot = True
            elif in_uniprot and s.startswith('<Database_field>UniProtAcc'):
                expect = 1
            elif expect and s.startswith('<Text>'):
                m = re.match(r'<Text>([^<]+)</Text>', s)
                if m and pid:
                    acc[m.group(1).strip()].add(pid)
                expect = 0
                in_uniprot = False
            elif s.startswith('<Database>') and in_uniprot and s != '<Database>UniProt':
                in_uniprot = False
    return acc


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    acc = accession_map(sys.argv[2])
    rows = kept = 0
    seen = set()
    for line in open(sys.argv[1], errors='replace'):
        f = line.rstrip('\n').split('\t')
        if len(f) != 6 or f[5] != 'Caenorhabditis elegans':
            continue
        rows += 1
        for pid in sorted(acc.get(f[0], ())):
            key = (pid, f[1])
            if key in seen:
                continue
            seen.add(key)
            sys.stdout.write('\t'.join([pid] + f[1:]) + '\n')
            kept += 1
    print('protein_reactome: %d accessions in the Protein dump, %d C. elegans rows, %d protein-pathway rows written'
          % (len(acc), rows, kept), file=sys.stderr)


if __name__ == '__main__':
    main()

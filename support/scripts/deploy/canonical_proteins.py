#!/usr/bin/env python3
"""
usage: canonical_proteins.py OUT.tsv --fasta FILE [FILE ...] --uniprot XML [XML ...]

Finds, for every UniProt entry, the WormBase protein(s) whose sequence is the UniProt canonical sequence.

WormBase has several proteins (isoforms) under one UniProt accession (about 1,000 accessions, 2,800 proteins), but
UniProt coordinates (InterPro regions, UniProt features) are valid for the UniProt canonical sequence only. The
uniprot-worm source reads OUT.tsv (property canonical.file) and sets Protein.isUniprotCanonical and attaches the
UniProt features only to the proteins listed there; protein2ipr-worm gives coordinates to the proteins that have
isUniprotCanonical = true.

Candidate proteins of an entry: the WormBase protein ids of its WormBase dbReferences ("protein sequence ID") and the
WormBase FASTA records whose header says uniprot=<accession>.
  1. md5 of the sequence equals md5 of the UniProt canonical sequence (every such candidate is listed: identical
     sequences are equally canonical)                                    method md5
  2. no md5 match: the single candidate with the same length             method length
  3. optional, off by default (--single-tolerance F, F > 0): the entry has exactly one candidate and its length differs from
     the UniProt length by at most F (fraction, e.g. 0.02)            method single
  4. otherwise the entry is written to OUT.tsv.nomatch (no protein is canonical)
Policy (decision of 2026-11-17): the default stays strict, equal sequence (md5) or equal length with one candidate. About
9,650 accessions (mostly C. briggsae) have one WormBase protein with another gene model than UniProt; UniProt coordinates on
such a protein are wrong or beyond its length (dhs-27 CE45036 is 320 aa, UniProt Q11177 816 aa; CBP39399 3,249 against 3,928),
so they get no positional data (no features, InterPro regions without start and end). Their non-positional ProteinDomain links
are kept by protein2ipr-worm. A tolerance only helps for near identical lengths and cannot tell a shifted gene model from an
identical one, so it is not used in builds.
OUT.tsv columns: accession, WormBase protein id, method. UniProt isoform sequences (<isoform>) are not used.
The FASTA files may be gzipped; headers are '>BM1 wormpep=BM32546 gene=... uniprot=A0A... ' (raw WormBase) or
'>BM32546' (prepped).
"""
import argparse
import gzip
import hashlib
import re
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict

NS = '{http://uniprot.org/uniprot}'


def opener(path):
    return gzip.open(path, 'rt') if path.endswith('.gz') else open(path, 'rt')


def read_fasta(paths):
    """returns (md5 by protein id, length by protein id, protein ids by uniprot accession)"""
    md5, length, by_acc = {}, {}, defaultdict(set)
    for path in paths:
        with opener(path) as fh:
            pid, parts = None, []

            def flush():
                if pid is not None and parts:
                    seq = ''.join(parts).upper()
                    md5[pid] = hashlib.md5(seq.encode()).hexdigest()
                    length[pid] = len(seq)

            for line in fh:
                line = line.rstrip('\n')
                if line.startswith('>'):
                    flush()
                    parts = []
                    m = re.search(r'wormpep=(\S+)', line)
                    pid = m.group(1) if m else line[1:].split()[0].split('|')[0]
                    m = re.search(r'uniprot=(\S+)', line)
                    if m:
                        by_acc[m.group(1)].add(pid)
                else:
                    parts.append(line.strip())
            flush()
    return md5, length, by_acc


def read_uniprot(paths):
    """yields (primary accession, md5, length, WormBase protein ids) of each entry"""
    for path in paths:
        for _, el in ET.iterparse(path, events=('end',)):
            if el.tag != NS + 'entry':
                continue
            acc = el.find(NS + 'accession')
            seq = el.find(NS + 'sequence')
            ids = []
            for ref in el.findall(NS + 'dbReference'):
                if ref.get('type') == 'WormBase':
                    for p in ref.findall(NS + 'property'):
                        if p.get('type') == 'protein sequence ID':
                            ids.append(p.get('value'))
            if acc is not None and seq is not None and seq.text:
                s = ''.join(seq.text.split()).upper()
                yield acc.text, hashlib.md5(s.encode()).hexdigest(), len(s), ids
            el.clear()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--fasta', nargs='+', required=True)
    ap.add_argument('--uniprot', nargs='+', required=True)
    ap.add_argument('--single-tolerance', type=float, default=0.0,
                    help='accept a single candidate whose length differs from UniProt by at most this fraction (default 0: off)')
    a = ap.parse_args()

    md5, length, by_acc = read_fasta(a.fasta)
    rows, nomatch, seen = [], [], set()
    stats = defaultdict(int)
    for acc, umd5, ulen, ids in read_uniprot(a.uniprot):
        if acc in seen:
            continue
        seen.add(acc)
        cands = sorted({i for i in ids if i in md5} | {i for i in by_acc.get(acc, ()) if i in md5})
        if not cands:
            stats['no candidate'] += 1
            continue
        hit = [c for c in cands if md5[c] == umd5]
        if hit:
            rows += [(acc, c, 'md5') for c in hit]
            stats['md5'] += 1
            continue
        same = [c for c in cands if length[c] == ulen]
        if len(same) == 1:
            rows.append((acc, same[0], 'length'))
            stats['length'] += 1
        elif (a.single_tolerance > 0 and len(cands) == 1
              and abs(length[cands[0]] - ulen) <= a.single_tolerance * ulen):
            rows.append((acc, cands[0], 'single'))
            stats['single'] += 1
        else:
            nomatch.append((acc, ','.join(cands)))
            stats['no match'] += 1
    with open(a.out, 'w') as fh:
        for r in rows:
            fh.write('\t'.join(r) + '\n')
    with open(a.out + '.nomatch', 'w') as fh:
        for r in nomatch:
            fh.write('\t'.join(r) + '\n')
    print('canonical_proteins: ' + ', '.join('%s %d' % kv for kv in sorted(stats.items()))
          + '; %d WormBase proteins in FASTA' % len(md5), file=sys.stderr)


if __name__ == '__main__':
    main()

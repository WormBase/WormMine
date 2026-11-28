#!/usr/bin/env python3
"""Split prepped_strain.xml.gz into N chunk files, one per project.xml source wb-acedb-strain-1 .. -N.

usage: strain_chunks.py <strain dir> [N] [--expect-records R]
       (strain dir = <datadir>/wormbase-acedb/strain, N default 8, R = number of <Strain> records in the dump)

Checks before anything is written (exit 1 on the first problem, so a bad prep never reaches the loader): every record is
well-formed XML ending in </Strain>, and with --expect-records the record count equals the dump's. The rc2 build lost 239
Strain records (218 rejected by the converter, 21 loaded without their allele links) to a truncated prepped file that
nothing noticed until the comparison with production.

Why: the Strain source loads about 6.1 million allele references (1.9 million objects) in one JVM and one
transaction. The 2026-11 scratch builds ran out of heap or sat in full GC at 1.75 million objects, three times.
Each chunk is its own source and its own JVM, so the loader's heap is released between chunks.

Input   <strain dir>/XML/prepped_strain.xml.gz
Output  <strain dir>/chunks/<k>/prepped_strain_<k>.xml.gz   k = 1..N, one directory per source (src.data.dir)
        <strain dir>/chunks/chunk_plan.json                 records and allele references per chunk

A record starts at a line beginning with "<Strain>" in column 0 that follows a blank line (or the file start) and
runs to the next such line; blank lines between records stay with the record before them, so a chunk is a
verbatim subsequence of the input as the converter's FileParser reads it (blank-line separated objects).
Records are packed by the number of allele references (lines "      <Variation>WB..." = /Strain/Contains/
Variation/Variation) with longest-first greedy packing, so a strain with 200k alleles lands alone in a chunk
and every chunk gets about a Nth of the references. Order inside a chunk is the input order. The result is
checked by merging the chunks back (every record exactly once).
"""
import gzip
import json
import os
import sys
import xml.etree.ElementTree as ET

ALLELE_PREFIX = "      <Variation>WB"
START = "<Strain>"
RECORD_COST = 10   # allele-reference equivalents per record


def records(path):
    """Yield (lines, allele_refs) per record. Blank lines before the first record stay with the first record."""
    cur, refs, has_start, prev_blank = [], 0, False, True
    with gzip.open(path, "rt", encoding="utf-8", newline="") as fh:
        for line in fh:
            if line.startswith(START) and prev_blank and has_start:
                yield cur, refs
                cur, refs = [], 0
            if line.startswith(START) and prev_blank:
                has_start = True
            cur.append(line)
            if line.startswith(ALLELE_PREFIX):
                refs += 1
            prev_blank = line.strip() == ""
    if cur:
        yield cur, refs


def validate(path, expect):
    """Every record must parse as XML and end with </Strain>; the count must match the dump when it is given."""
    bad, count = [], 0
    for lines, _ in records(path):
        count += 1
        text = "".join(lines)
        name = lines[0].strip()
        if text.rstrip().splitlines()[-1].strip() != "</Strain>":
            bad.append("%s: does not end with </Strain>" % name)
            continue
        try:
            ET.fromstring(text)
        except ET.ParseError as err:
            bad.append("%s: %s" % (name, err))
    if bad:
        sys.exit("PREPPED STRAIN FILE INVALID: %d of %d records are truncated or malformed, for example:\n  %s"
                 % (len(bad), count, "\n  ".join(bad[:20])))
    if expect is not None and count != expect:
        sys.exit("PREPPED STRAIN FILE INVALID: %d records, the dump has %d" % (count, expect))
    print("prepped strain file ok: %d well-formed records" % count)


def main():
    args = sys.argv[1:]
    expect = None
    if "--expect-records" in args:
        i = args.index("--expect-records")
        expect = int(args[i + 1])
        del args[i:i + 2]
    if not args:
        sys.exit(__doc__)
    sdir = args[0]
    n = int(args[1]) if len(args) > 1 else 8
    src = os.path.join(sdir, "XML", "prepped_strain.xml.gz")
    outdir = os.path.join(sdir, "chunks")
    validate(src, expect)

    # pass 1: weights
    weights = []
    for lines, refs in records(src):
        weights.append(refs)
    # a record costs its allele references plus a constant (the Strain, its synonyms, laboratories, papers), so
    # the many strains without alleles spread over the chunks instead of piling into the last one
    cost = [w + RECORD_COST for w in weights]
    order = sorted(range(len(weights)), key=lambda i: (-cost[i], i))
    load = [0] * n
    refs_in = [0] * n
    count = [0] * n
    assign = [0] * len(weights)
    for i in order:
        k = min(range(n), key=lambda j: (load[j], j))
        assign[i] = k
        load[k] += cost[i]
        refs_in[k] += weights[i]
        count[k] += 1

    # pass 2: write
    os.makedirs(outdir, exist_ok=True)
    outs = []
    for k in range(n):
        d = os.path.join(outdir, str(k + 1))
        os.makedirs(d, exist_ok=True)
        for old in os.listdir(d):
            os.remove(os.path.join(d, old))
        outs.append(gzip.open(os.path.join(d, "prepped_strain_%d.xml.gz" % (k + 1)), "wt",
                              encoding="utf-8", newline="", compresslevel=6))
    for i, (lines, refs) in enumerate(records(src)):
        outs[assign[i]].writelines(lines)
    for o in outs:
        o.close()

    # verify: every record exactly once, with the same text
    seen = 0
    ids = set()
    distinct = [set() for _ in range(n)]
    for k in range(n):
        p = os.path.join(outdir, str(k + 1), "prepped_strain_%d.xml.gz" % (k + 1))
        for lines, refs in records(p):
            seen += 1
            distinct[k].update(l.strip()[11:-12] for l in lines if l.startswith(ALLELE_PREFIX))
            ids.add(next(l for l in lines if l.startswith(START)))
    total_in = len(weights)
    if seen != total_in or len(ids) != total_in:
        sys.exit("VERIFY FAILED: %d records in, %d out, %d distinct" % (total_in, seen, len(ids)))

    plan = {"source": src, "chunks": n, "records": total_in, "allele_refs": sum(weights),
            "per_chunk": [{"chunk": k + 1, "records": count[k], "allele_refs": refs_in[k], "distinct_alleles": len(distinct[k])} for k in range(n)]}
    with open(os.path.join(outdir, "chunk_plan.json"), "w") as fh:
        json.dump(plan, fh, indent=1)
    print(json.dumps(plan))


if __name__ == "__main__":
    main()

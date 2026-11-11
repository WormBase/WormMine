#!/usr/bin/env python3
"""Split the prepped Interaction file into curated and predicted interactions.

usage: split_interaction.py prepped_interaction.xml[.gz] curated.xml[.gz] predicted.xml[.gz]

An interaction is predicted when its Interaction_type is <Predicted> (WormNet-style predictions, 388,679 in
WS298); everything else is curated (93,293). The two sets are separate sources in project.xml
(wb-acedb-interaction and wb-acedb-interaction-predicted, mapping files interaction_mapping.properties and
interaction_mapping_predicted.properties), so each loads in its own JVM and the predicted set can be dropped
without touching the curated one.

Objects are copied byte for byte. The test is the tag <Predicted>, which only occurs inside Interaction_type.
The script fails if the two outputs do not add up to the input object count. Stdlib only.
"""
import gzip
import sys


def open_in(path):
    return gzip.open(path, 'rt', encoding='utf-8', newline='') if path.endswith('.gz') else open(path, encoding='utf-8', newline='')


def open_out(path):
    return gzip.open(path, 'wt', encoding='utf-8', newline='') if path.endswith('.gz') else open(path, 'w', encoding='utf-8', newline='')


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    src_path, cur_path, pre_path = sys.argv[1:4]
    counts = {'curated': 0, 'predicted': 0}
    starts = 0
    buf = []

    def flush():
        if not buf:
            return
        text = ''.join(buf)
        if '<Predicted>' in text:
            pre.write(text)
            counts['predicted'] += 1
        else:
            cur.write(text)
            counts['curated'] += 1

    with open_in(src_path) as src, open_out(cur_path) as cur, open_out(pre_path) as pre:
        for line in src:
            if line.startswith('<Interaction>'):
                starts += 1
                flush()
                buf = [line]
            elif buf:
                buf.append(line)
        flush()
    if counts['curated'] + counts['predicted'] != starts:
        sys.exit('object count mismatch: %d in, %s out' % (starts, counts))
    print('interactions %d: curated %d, predicted %d' % (starts, counts['curated'], counts['predicted']), file=sys.stderr)


if __name__ == '__main__':
    main()

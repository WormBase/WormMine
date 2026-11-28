#!/usr/bin/env python3
"""Give every Organism that the Strain source creates an NCBI taxon id.

Strain organisms are created from /Strain/Species/Species (strain_mapping.properties, organism.name, key = name).
Only the species listed in support/XML/Species.xml (source wb-acedb-species) carry a taxonId; any other species
becomes an Organism with taxonId NULL, which breaks the entrez-organism source (one null key, "...,null" sent to
NCBI esummary).  This script finds the Strain species that are missing from Species.xml, looks each one up in
NCBI Taxonomy by exact scientific name and appends a <Species> object with its taxon id.  Names that NCBI does not
know exactly (for example 'Caenorhabditis sp. 34') are printed as unresolved and left out; the
wormmine-entrez-organism source skips Organisms without a taxonId.

usage: strain_species_taxa.py STRAIN_XML[.gz] SPECIES_XML [--write] [--check-existing]
  default: report only.  --write appends the resolved species to SPECIES_XML.
  --check-existing: ask esummary about the ids already in SPECIES_XML and print the ones NCBI cannot resolve.
Needs network access to eutils.ncbi.nlm.nih.gov (not used during a build; run when Species.xml is updated).
"""
import gzip
import re
import sys
import time
import urllib.parse
import urllib.request

EUTILS = "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/"


def fetch(url):
    time.sleep(0.4)  # stay under 3 requests per second without an API key
    with urllib.request.urlopen(url, timeout=30) as r:
        return r.read().decode("utf-8")


def strain_species(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    names = set()
    for obj in re.findall(r"<Strain\b.*?</Strain>", text, re.S):
        for m in re.finditer(r"<Species>\s*<Species>([^<]+)</Species>", obj):
            names.add(m.group(1).strip())
        # raw dump form: <Species><Species>name ...
        for m in re.finditer(r"<Species>\s*<Species\b[^>]*>([^<]+)<", obj):
            names.add(m.group(1).strip())
    names.discard("Unknown species")  # excluded by strain_mapping.properties
    return names


def species_entries(path):
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    return {m.group(1).strip(): m.group(2)
            for m in re.finditer(r"<Species>\s*([^<\n]+?)\s*<NCBITaxonomyID>\s*<Int>(\d+)</Int>", text)}


def lookup(name):
    q = urllib.parse.quote_plus('"%s"[Scientific Name]' % name)
    xml = fetch(EUTILS + "esearch.fcgi?db=taxonomy&term=" + q)
    ids = re.findall(r"<Id>(\d+)</Id>", xml)
    return ids[0] if len(ids) == 1 else None


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    strain_xml, species_xml = args
    known = species_entries(species_xml)
    if "--check-existing" in argv:
        for name, taxid in sorted(known.items()):
            if "<ERROR>" in fetch(EUTILS + "esummary.fcgi?db=taxonomy&retmode=xml&id=" + taxid):
                print("NCBI cannot resolve %s for %s" % (taxid, name))
    missing = sorted(strain_species(strain_xml) - set(known))
    found, unresolved = {}, []
    for name in missing:
        taxid = lookup(name)
        if taxid:
            found[name] = taxid
        else:
            unresolved.append(name)
    print("strain species not in Species.xml: %d, resolved %d, unresolved %d"
          % (len(missing), len(found), len(unresolved)))
    for name in unresolved:
        print("unresolved\t" + name)
    if "--write" in argv and found:
        with open(species_xml, "a", encoding="utf-8") as fh:
            for name, taxid in sorted(found.items()):
                fh.write("\n<Species>%s\n  <NCBITaxonomyID>\n    <Int>%s</Int>\n  </NCBITaxonomyID>\n</Species>\n"
                         % (name, taxid))
        print("appended %d species to %s" % (len(found), species_xml))
    for name, taxid in sorted(found.items()):
        print("resolved\t%s\t%s" % (name, taxid))


if __name__ == "__main__":
    main(sys.argv[1:])

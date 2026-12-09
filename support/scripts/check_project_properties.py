#!/usr/bin/env python3
"""Checks that every <property> of every <source> in project.xml reaches a setter of the converter.

InterMine's DynamicAttributeTask matches a property to a converter setter setXyz only under the names
"xyz" (lower case), "xyz" in camel case and a dotted form that starts each word after the first with a dot
(allianceDiseaseSources: alliancediseasesources, allianceDiseaseSources, alliance.disease.sources). Any other
spelling, e.g. alliance.diseaseSources, is silently ignored and the converter runs unfiltered.

    check_project_properties.py <project.xml> <bio-sources dir> [source name ...]

Also flags location= on any property other than src.data.dir and src.data.file in every source (stock or local):
the InterMine 5.0.6 integrate plugin passes only value= to the converter, so location= on another property (canonical.file
of uniprot-worm was one) is never delivered and the converter runs without it.

Reads setters from the converter Java source of each source type found in <bio-sources dir>/<type>/. Source
types without a local module (stock InterMine sources) and the generic properties (src.data.dir*, dump,
mapping.file, key.file, source.class, rejects.file, data.set, osAlias, debug...) are skipped. Exit 1 on a
property that matches no setter.
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

GENERIC = {"src.data.dir", "src.data.dir.includes", "src.data.dir.excludes", "osAlias"}


LOCATION_OK = {"src.data.dir", "src.data.file"}


def accepted_names(setter):
    words = re.findall(r"[A-Z][a-z0-9]*", setter)
    return {"".join(words).lower(), words[0].lower() + "".join(words[1:]),
            ".".join(w.lower() for w in words)}


def setters(module_dir):
    names = {}
    for root, _dirs, files in os.walk(os.path.join(module_dir, "src", "main", "java")):
        for f in files:
            if f.endswith("Converter.java"):
                text = open(os.path.join(root, f), encoding="utf-8").read()
                for m in re.finditer(r"public\s+void\s+set([A-Z]\w*)\s*\(\s*String\s", text):
                    for n in accepted_names(m.group(1)):
                        names[n] = "set" + m.group(1)
    return names


def main(project, bio_dir):
    problems = 0
    tree = ET.parse(project)
    for src in tree.getroot().iter("source"):
        stype = src.get("type")
        for prop in src.findall("property"):
            if prop.get("location") is not None and prop.get("name") not in LOCATION_OK:
                problems += 1
                print("%s (%s): property %s uses location=, which the integrate plugin does not pass to the converter; use value="
                      % (src.get("name"), stype, prop.get("name")))
        module = os.path.join(bio_dir, stype)
        if not os.path.isdir(module):
            continue
        known = setters(module)
        if not known:
            continue
        for prop in src.findall("property"):
            name = prop.get("name")
            if name in GENERIC or name in known:
                continue
            problems += 1
            print("%s (%s): property %s matches no setter; accepted: %s"
                  % (src.get("name"), stype, name, ", ".join(sorted(known))))
    print("check_project_properties: %d problem(s)" % problems)
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2]))

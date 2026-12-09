#!/bin/bash
# usage: person.sh [WSnnn]    (settings: see prep_env.sh)
# Person source: invalid persons dropped and the record cut down to the public research profile (name, ORCID,
# institution, country, web page, laboratory, publications, supervisors) by prep_person.py; no e-mail, phone,
# street or old addresses, contact tracking or comments. Then text prep. No gene references.
# Loads after laboratory and paper (Person.laboratories, Person.publications).
source "$(dirname "$0")/prep_env.sh"

echo 'person'
prep_dirs person
copy_mapping person person_mapping.properties
tmp="$(mktemp -d "${TMPDIR:-/tmp}/person_prep.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
dump Person > "$tmp/Person.xml"
python3 "$SCRIPTS/prep_person.py" --stats "$ACEDIR/person/prep_stats.json" "$tmp/Person.xml" \
  | text_prep | gz > "$ACEDIR/person/XML/prepped_person.xml.gz"

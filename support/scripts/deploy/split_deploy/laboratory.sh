#!/bin/bash
# usage: laboratory.sh [WSnnn]    (settings: see prep_env.sh)
# Laboratory source: text prep, then the representative's name from the Person dump. No gene references.
source "$(dirname "$0")/prep_env.sh"

echo 'laboratory'
prep_dirs laboratory
copy_mapping laboratory laboratory_mapping.properties
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lab_prep.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
dump Person > "$tmp/Person.xml"
dump Laboratory | text_prep \
  | python3 "$SCRIPTS/prep_laboratory_names.py" --person "$tmp/Person.xml" | gz > "$ACEDIR/laboratory/XML/prepped_laboratory.xml.gz"

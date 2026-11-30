#!/bin/bash
# usage: set_scratch_config.sh [MINE_DIR]
#
# Points a WormMine checkout at a scratch datadir and scratch Solr cores. Edits MINE_DIR in place, so run it on the
# build copy (never on a checkout that feeds a live mine). MINE_DIR defaults to /opt/intermine/wormmine.
#
#   DATADIR                 value of the &datadir; entity in project.xml (required; must be absolute)
#   SOLR_SEARCH_CORE        keyword search core       (default wormmine-scratch-search)
#   SOLR_AUTOCOMPLETE_CORE  autocomplete core         (default wormmine-scratch-autocomplete)
#   SOLR_BASE               Solr of the build host    (default http://localhost:8983/solr; must be localhost)
#
# project.xml reads the datadir from an internal DTD entity, which a property cannot override, hence the sed.
# keyword_search.properties and objectstoresummary.config.properties (dbmodel/resources) hold the Solr URLs; the
# first one shadows the mine properties during postprocess.
set -euo pipefail

mine="${1:-/opt/intermine/wormmine}"
datadir="${DATADIR:?set DATADIR to the scratch datadir}"
search="${SOLR_SEARCH_CORE:-wormmine-scratch-search}"
auto="${SOLR_AUTOCOMPLETE_CORE:-wormmine-scratch-autocomplete}"
solr="${SOLR_BASE:-http://localhost:8983/solr}"

case "$datadir" in /*) ;; *) echo "DATADIR must be absolute" >&2; exit 1;; esac
case "$solr" in http://localhost:*|http://127.0.0.1:*) ;; *) echo "SOLR_BASE must be localhost" >&2; exit 1;; esac
for core in "$search" "$auto"; do
  case "$core" in wormmine-search|wormmine-autocomplete) echo "refusing live core name $core" >&2; exit 1;; esac
done
for f in project.xml dbmodel/resources/keyword_search.properties dbmodel/resources/objectstoresummary.config.properties; do
  [ -f "$mine/$f" ] || { echo "$mine/$f not found" >&2; exit 1; }
done

sed -i "s#^<!ENTITY datadir \"[^\"]*\">#<!ENTITY datadir \"$datadir\">#" "$mine/project.xml"
sed -i "s#^index.solrurl *=.*#index.solrurl = $solr/$search#" "$mine/dbmodel/resources/keyword_search.properties"
sed -i "s#^autocomplete.solrurl *=.*#autocomplete.solrurl = $solr/$auto#" "$mine/dbmodel/resources/objectstoresummary.config.properties"

grep -n '^<!ENTITY datadir' "$mine/project.xml"
grep -n 'solrurl' "$mine/dbmodel/resources/keyword_search.properties" "$mine/dbmodel/resources/objectstoresummary.config.properties"

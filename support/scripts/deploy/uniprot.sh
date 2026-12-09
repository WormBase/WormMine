#!/bin/bash
# usage: uniprot.sh
#
# Downloads the data of the uniprot-worm, interpro, interpro-go and protein2ipr-worm sources of project.xml into
# <datadir>/uniprot and <datadir>/interpro. Called by deploy.sh; can be run alone.
#
# Settings (environment variables):
#   DATADIR         the datadir (required; the one project.xml reads through &datadir;)
#   UNIPROT_TAXA    taxon ids to load, space separated (default: C. elegans, C. briggsae, B. malayi, S. ratti: the
#                   species whose proteins WormBase maps to UniProt accessions; the value of uniprot.organisms in project.xml)
#   UNIPROT_RAW     directory that keeps the downloaded .gz files (default <datadir>/uniprot/raw); a file already
#                   there is not downloaded again
#   INTERPRO_URL    InterPro release directory (default the current release on ftp.ebi.ac.uk)
#
# Layout produced (project.xml):
#   uniprot/<taxon>_uniprot_sprot.xml, <taxon>_uniprot_trembl.xml   uniprot-worm (plain XML, the converter reads FileReader)
#   uniprot/canonical_proteins.tsv                                  accession, WormBase protein id: the protein whose sequence is the
#                                                                   UniProt canonical one (canonical_proteins.py); uniprot-worm canonical.file
#   uniprot/RELEASE.txt                                             UniProt release of the downloads
#   interpro/interpro.xml, interpro/interpro2go                    interpro, interpro-go
#   interpro/protein2ipr.dat.gz                                     protein2ipr-worm: only the lines of accessions that
#                                                                   are in the UniProt files (the full file is 13 GB gz,
#                                                                   about 100 GB plain, and is never stored)
#   interpro/RELEASE.txt                                            InterPro release
#   uniprot/keywlist.xml                                            uniprot-keywords (names and definitions of the UniProt keywords)
#
# Downloads go to a temporary file and are moved into place when they are not empty and gzip -t passes.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
datadir="${DATADIR:?DATADIR is required}"
taxa="${UNIPROT_TAXA:-6239 6238 6279 34506}"
raw="${UNIPROT_RAW:-$datadir/uniprot/raw}"
ipr="${INTERPRO_URL:-https://ftp.ebi.ac.uk/pub/databases/interpro/current_release}"
udir="$datadir/uniprot"
idir="$datadir/interpro"

die() { echo "ERROR: $*" >&2; exit 1; }
case "$datadir" in /|"") die "DATADIR is empty or /";; esac
mkdir -p "$raw" "$udir" "$idir" || die "cannot create directories"

# get_gz <url> <dest.gz> [header file] : download, keep only a complete gzip file
get_gz() {
  local url="$1" dest="$2" hdr="${3:-/dev/null}" tmp
  [ -s "$dest" ] && gzip -t "$dest" 2>/dev/null && { echo "have $dest"; return 0; }
  tmp="$dest.part"
  curl -s -L --retry 3 --max-time 3000 -D "$hdr" -o "$tmp" "$url" || { rm -f "$tmp"; return 1; }
  if [ -s "$tmp" ] && gzip -t "$tmp" 2>/dev/null; then mv "$tmp" "$dest"; else rm -f "$tmp"; return 1; fi
}

echo '== UniProt'
for t in $taxa; do
  for kind in sprot:true trembl:false; do
    n="${kind%%:*}"; r="${kind##*:}"
    out="$udir/${t}_uniprot_${n}.xml"
    [ -s "$out" ] && { echo "have $out"; continue; }
    get_gz "https://rest.uniprot.org/uniprotkb/stream?query=(organism_id:${t})%20AND%20(reviewed:${r})&format=xml&compressed=true" \
           "$raw/${t}_uniprot_${n}.xml.gz" "$raw/${t}.${n}.headers" || die "UniProt download for taxon $t ($n)"
    gzip -dc "$raw/${t}_uniprot_${n}.xml.gz" > "$out.part" && mv "$out.part" "$out" || die "unpack $t $n"
  done
done
rel="$(grep -hi '^x-uniprot-release' "$raw"/*.headers 2>/dev/null | tr -d '\r' | sort -u | tr '\n' ' ')"
echo "${rel:-unknown release}" > "$udir/RELEASE.txt"

echo '== UniProt keywords'
if [ ! -s "$udir/keywlist.xml" ]; then
  get_gz "https://ftp.uniprot.org/pub/databases/uniprot/current_release/knowledgebase/complete/docs/keywlist.xml.gz" "$raw/keywlist.xml.gz" || die "keywlist.xml.gz"
  gzip -dc "$raw/keywlist.xml.gz" > "$udir/keywlist.xml.part" && mv "$udir/keywlist.xml.part" "$udir/keywlist.xml" || die "unpack keywlist.xml"
fi

echo '== InterPro'
if [ ! -s "$idir/interpro.xml" ]; then
  get_gz "$ipr/interpro.xml.gz" "$raw/interpro.xml.gz" || die "interpro.xml.gz"
  want="$(curl -s -L "$ipr/interpro.xml.gz.md5" | awk '{print $1}')"
  have="$(md5sum "$raw/interpro.xml.gz" | awk '{print $1}')"
  [ -z "$want" ] || [ "$want" = "$have" ] || die "interpro.xml.gz md5 $have, expected $want"
  gzip -dc "$raw/interpro.xml.gz" > "$idir/interpro.xml.part" && mv "$idir/interpro.xml.part" "$idir/interpro.xml" || die "unpack interpro.xml"
fi
if [ ! -s "$idir/interpro2go" ]; then
  curl -s -L --retry 3 -o "$idir/interpro2go.part" "$ipr/interpro2go" && [ -s "$idir/interpro2go.part" ] && mv "$idir/interpro2go.part" "$idir/interpro2go" || die "interpro2go"
fi
curl -s -L "$ipr/release_notes.txt" | grep -m1 '^Release [0-9]' > "$idir/RELEASE.txt"

echo '== canonical WormBase proteins'
# UniProt coordinates (features, InterPro regions) are valid for the UniProt canonical sequence only; WormBase isoforms that share
# an accession have other sequences. canonical_proteins.py finds the WormBase protein whose sequence equals the UniProt canonical
# one (md5, then length), from the WormBase protein FASTA files that deploy.sh downloads. The files must be there: without them
# every isoform of an accession would be loaded as canonical again.
fasta=( "$datadir"/fasta/*/proteins/raw/*.protein.fa )
[ -s "${fasta[0]}" ] || die "no WormBase protein FASTA (fasta/<species>/proteins/raw/*.protein.fa) in $datadir"
ufiles=()
for t in $taxa; do ufiles+=( "$udir/${t}_uniprot_sprot.xml" "$udir/${t}_uniprot_trembl.xml" ); done
python3 -I "$here/canonical_proteins.py" "$udir/canonical_proteins.tsv.part" --fasta "${fasta[@]}" --uniprot "${ufiles[@]}" \
  && [ -s "$udir/canonical_proteins.tsv.part" ] || { rm -f "$udir"/canonical_proteins.tsv.part*; die "canonical_proteins.py failed"; }
mv "$udir/canonical_proteins.tsv.part" "$udir/canonical_proteins.tsv"
mv "$udir/canonical_proteins.tsv.part.nomatch" "$udir/canonical_proteins.nomatch.tsv"
echo "canonical proteins: $(wc -l < "$udir/canonical_proteins.tsv") rows, $(wc -l < "$udir/canonical_proteins.nomatch.tsv") accessions without a matching WormBase isoform"

echo '== protein2ipr (filtered while downloading)'
if [ ! -s "$idir/protein2ipr.dat.gz" ]; then
  # accessions of all UniProt entries of the loaded taxa (primary and secondary)
  for t in $taxa; do cat "$udir/${t}_uniprot_sprot.xml" "$udir/${t}_uniprot_trembl.xml"; done \
    | grep -o '<accession>[^<]*</accession>' | sed 's/<[^>]*>//g' | sort -u > "$idir/accessions.txt"
  [ -s "$idir/accessions.txt" ] || die "no UniProt accessions found"
  echo "$(wc -l < "$idir/accessions.txt") accessions"
  # one connection to ftp.ebi.ac.uk gives about 1 MB/s (3.5 hours for 13.7 GB); fetch_ranges.py reads parallel byte ranges
  # in order (about 25 minutes)
  python3 -I "$here/fetch_ranges.py" "$ipr/protein2ipr.dat.gz" 64 8 \
    | gzip -dc \
    | awk -F'\t' 'NR==FNR { a[$1]; next } ($1 in a)' "$idir/accessions.txt" - \
    | gzip -c > "$idir/protein2ipr.dat.gz.part"
  rc=("${PIPESTATUS[@]}")
  if [ "${rc[0]}" -ne 0 ] || [ "${rc[1]}" -ne 0 ] || [ "${rc[2]}" -ne 0 ] || [ "${rc[3]}" -ne 0 ]; then
    rm -f "$idir/protein2ipr.dat.gz.part"; die "protein2ipr stream failed (${rc[*]})"
  fi
  gzip -t "$idir/protein2ipr.dat.gz.part" && [ -s "$idir/protein2ipr.dat.gz.part" ] || die "protein2ipr filter produced no usable file"
  mv "$idir/protein2ipr.dat.gz.part" "$idir/protein2ipr.dat.gz"
fi
echo "protein2ipr lines: $(gzip -dc "$idir/protein2ipr.dat.gz" | wc -l)"
echo 'UniProt and InterPro data ready'

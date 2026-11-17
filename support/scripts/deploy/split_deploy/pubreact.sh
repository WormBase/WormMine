#!/bin/bash
# usage: pubreact.sh [WSnnn]    (settings: see prep_env.sh)
# Inputs of the worm-pubmed, worm-reactome, worm-biogrid and worm-intact sources. Run after gene.sh (needs gene/gene_ids.txt)
# and with the Gene, Paper and Interaction dumps in SOURCEDIR.
#   PUBMED_CACHE   optional directory with pubmed_*.xml.gz from an earlier run; copied in first, so only new PMIDs are fetched
#   NCBI_API_KEY   optional, raises the efetch rate limit (never printed)
#   REACTOME_URL, BIOGRID_URL, INTACT_URL   override the download URLs
# Output under $DATADIR: reactome/, biogrid/, intact/, ppi/, pubmed/, and pubreact_sources.txt (URLs, dates, sizes).
source "$(dirname "$0")/prep_env.sh"

REACTOME_URL="${REACTOME_URL:-https://reactome.org/download/current/Ensembl2Reactome_All_Levels.txt}"
BIOGRID_URL="${BIOGRID_URL:-https://downloads.thebiogrid.org/Download/BioGRID/Latest-Release/BIOGRID-ORGANISM-LATEST.tab3.zip}"
INTACT_URL="${INTACT_URL:-https://ftp.ebi.ac.uk/pub/databases/intact/current/psi25/species/caeel.zip}"
PR="$INTERMINE/support/pubreact"

[ -s "$GENE_IDS" ] || { echo "ERROR: $GENE_IDS missing, run gene.sh first" >&2; exit 1; }
for c in Gene Paper Interaction; do
  [ -f "$SOURCEDIR/$c.xml.gz" ] || [ -f "$SOURCEDIR/$c.xml" ] || { echo "ERROR: dump $c missing in $SOURCEDIR" >&2; exit 1; }
done

work="$(mktemp -d "${TMPDIR:-/tmp}/pubreact.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -vp "$DATADIR/reactome" "$DATADIR/biogrid" "$DATADIR/intact" "$DATADIR/ppi" "$DATADIR/pubmed"
log="$DATADIR/pubreact_sources.txt"
{ echo "pubreact inputs for $WBREL, $(date -u +%Y-%m-%dT%H:%M:%SZ)"; } > "$log"

# download <url> <dest> : to a temporary file, moved into place only when not empty
download() {
  local url="$1" dest="$2" tmp
  tmp="$(mktemp "$dest.part.XXXXXX")"
  if ! curl -fsSL --retry 3 --max-time 1800 -o "$tmp" "$url" || [ ! -s "$tmp" ]; then
    rm -f "$tmp"; echo "ERROR: download of $url failed or empty" >&2; return 1
  fi
  mv "$tmp" "$dest"
}

# Reactome: the C. elegans rows of the Ensembl mapping (WBGene ids). Release in the log from ReactomePathways.
echo 'reactome'
download "$REACTOME_URL" "$work/ens2reactome.txt"
grep -a 'Caenorhabditis elegans' "$work/ens2reactome.txt" > "$DATADIR/reactome/Ensembl2Reactome_All_Levels.txt" \
  || { echo "ERROR: no C. elegans rows in Reactome file" >&2; exit 1; }
echo "reactome: $REACTOME_URL $(wc -l < "$DATADIR/reactome/Ensembl2Reactome_All_Levels.txt") C. elegans rows" >> "$log"

# BioGRID: the C. elegans member of the organism archive
echo 'biogrid'
download "$BIOGRID_URL" "$work/biogrid.zip"
unzip -o -q -j "$work/biogrid.zip" 'BIOGRID-ORGANISM-Caenorhabditis_elegans-*.tab3.txt' -d "$DATADIR/biogrid"
biogrid="$(ls "$DATADIR"/biogrid/BIOGRID-ORGANISM-Caenorhabditis_elegans-*.tab3.txt | head -1)"
[ -s "$biogrid" ] || { echo "ERROR: no C. elegans member in the BioGRID archive" >&2; exit 1; }
echo "biogrid: $BIOGRID_URL $(basename "$biogrid")" >> "$log"

# IntAct: psi25 species files (the negative file stays, the converter skips it)
echo 'intact'
download "$INTACT_URL" "$work/caeel.zip"
unzip -o -q -j "$work/caeel.zip" 'caeel*.xml' -d "$DATADIR/intact"
echo "intact: $INTACT_URL $(ls "$DATADIR"/intact/caeel*.xml | wc -l) files" >> "$log"

# the prep scripts read <Class>.xml.gz
mkdir -p "$work/dumps"
for c in Gene Paper Interaction; do
  if [ -f "$SOURCEDIR/$c.xml.gz" ]; then ln -s "$SOURCEDIR/$c.xml.gz" "$work/dumps/$c.xml.gz"
  else gz < "$SOURCEDIR/$c.xml" > "$work/dumps/$c.xml.gz"; fi
done

# ppi inputs, restricted to the genes the Gene source loads
echo 'ppi inputs'
python3 -I "$PR/prep_ppi_inputs.py" "$work/dumps" "$biogrid" "$DATADIR/ppi" "$GENE_IDS"

# PubMed: PMIDs of the papers, BioGRID and IntAct; resumable fetch into the cache directory
echo 'pubmed'
if [ -n "${PUBMED_CACHE:-}" ] && [ -d "$PUBMED_CACHE" ]; then cp -n "$PUBMED_CACHE"/pubmed_*.xml.gz "$DATADIR/pubmed/"; fi
# InterPro (68,700 PMIDs) and UniProt cite PMIDs too (uniprot.sh runs before this script in deploy.sh); the stub Publications of
# the interpro and uniprot-worm sources stay without title and abstract when their PMIDs are not in the cache
extra=("$DATADIR"/intact/caeel*.xml "$DATADIR"/uniprot/*_uniprot_*.xml "$DATADIR"/interpro/interpro.xml)
python3 -I "$PR/make_pmid_list.py" "$work/dumps/Paper.xml.gz" "$biogrid" "${extra[@]}" > "$work/pmids.txt"
echo "pubmed: $(wc -l < "$work/pmids.txt") PMIDs requested from eutils efetch" >> "$log"
python3 -I "$PR/fetch_pubmed.py" "$work/pmids.txt" "$DATADIR/pubmed"
python3 -I "$PR/wb_paper_fields.py" "$work/dumps/Paper.xml.gz" > "$DATADIR/pubmed/wb_paper_fields.tsv"
echo "pubmed: $(ls "$DATADIR"/pubmed/pubmed_*.xml.gz | wc -l) cache files, $(wc -l < "$DATADIR/pubmed/wb_paper_fields.tsv") papers in wb_paper_fields.tsv" >> "$log"
cat "$log"

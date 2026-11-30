#!/bin/bash
# usage: run_full_build.sh --prod-db NAME --items-db NAME --userprofile-db NAME [options]
#
# Full WormMine build on the build host, with the guards that earlier builds lacked:
#
#   1. DB-name guard. Aborts unless db.production, db.common-tgt-items and db.userprofile-production in every
#      properties file gradle can read (~/.intermine/<mine>.properties and <mine dir>/<mine>.properties) equal the
#      names passed in. It runs before builddb, before every source and before every post-process.
#   2. Model guard. After the bio-sources install, ":dbmodel:clean :dbmodel:build" is run (gradle treats :dbmodel:build
#      as up to date when only the installed source jars changed, and builddb then ran with a stale model: the
#      scratch build 2 of 2026-11 lost 3.5 h that way). The class count of the built genomic_model.xml is printed,
#      every class declared by an *_additions.xml of a source in project.xml must be in it (the expected set is
#      computed from the additions files, not hard coded), and --expected-classes N (or EXPECTED_CLASSES=N) pins the
#      exact count (132 for feat/ws298-model).
#   3. One gradle call per source (builddb once, then "integrate -Psource=<name>" for each project.xml source in
#      order, comments ignored), then one gradle call per post-process (one JVM each: the 5.x postprocess leaks
#      connections). Every call is tee'd to <logs>/NN_<step>.log, timings go to <logs>/timings.txt, a finished
#      step leaves <logs>/NN_<step>.done so a rerun resumes (--fresh removes them; builddb is NOT repeated once done).
#   4. After the post-processes: post_build_datasets.sql (empty WormBaseAcedbConverter DataSet removed,
#      "FlyMine intergenic regions" renamed to WormMine and attached to a DataSource WormMine).
#
# Options (defaults in brackets):
#   --mine-dir DIR        WormMine checkout to build in            [/opt/intermine/wormmine]
#   --bio-dir DIR         wormmine-bio-sources checkout            [/opt/intermine/wormmine-bio-sources]
#   --mine-name NAME      properties file base name                [wormmine]
#   --logs DIR            log directory                            [<mine-dir>/../logs/full_build]
#   --expected-classes N  exact class count of the merged model    [none]
#   --mine-url URL        URL stored on the WormMine DataSource    [https://wormmine.alliancegenome.org]
#   --skip-install        do not run "gradlew install" in the bio-sources checkout
#   --skip-postprocess P  comma separated post-process names to leave out (for example create-search-index,
#                         create-autocomplete-index when no Solr is reachable)
#   --fresh               forget finished steps (logs of the old run are kept with a .old suffix)
#   --dry-run             run only the guard and the model check (and install/model build), no database call
#   --xmx SIZE            gradle JVM heap                          [7g]
#   --analyze-after RE    after every source step whose name matches the egrep RE (and that ran in this call, not one
#                         skipped as done), run ANALYZE on the tracker table: the tracker is the biggest table and its
#                         statistics go stale while chunked sources add tens of millions of rows [none]
#   --fail-on-rejects RE  after every source step whose name matches the egrep RE, stop (exit 5) when the source's rejects file
#                         (property rejects.file in project.xml) is not empty: the converter writes there every object it
#                         could not convert, and the rc2 build lost 218 Strain records that way without any error [none]
#   --jvm-opts "OPTS"     extra JVM options for the gradle build JVM (appended to org.gradle.jvmargs after -Xmx),
#                         for example the -D system properties that pin the XML factory implementations [none]
#
# Never prints credential values. Run it from anywhere; it changes into --mine-dir.
set -uo pipefail

MINE=/opt/intermine/wormmine
BIO=/opt/intermine/wormmine-bio-sources
NAME=wormmine
LOGS=""
EXPECTED="${EXPECTED_CLASSES:-}"
MINE_URL=https://wormmine.alliancegenome.org
SKIP_INSTALL=0; FRESH=0; DRY=0; XMX=7g; SKIP_PP=""; JVMOPTS=""; ANALYZE_RE=""; REJECTS_RE=""
PROD=""; ITEMS=""; UPROF=""

while [ $# -gt 0 ]; do
  case "$1" in
    --prod-db) PROD="$2"; shift 2;;
    --items-db) ITEMS="$2"; shift 2;;
    --userprofile-db) UPROF="$2"; shift 2;;
    --mine-dir) MINE="$2"; shift 2;;
    --bio-dir) BIO="$2"; shift 2;;
    --mine-name) NAME="$2"; shift 2;;
    --logs) LOGS="$2"; shift 2;;
    --expected-classes) EXPECTED="$2"; shift 2;;
    --mine-url) MINE_URL="$2"; shift 2;;
    --skip-install) SKIP_INSTALL=1; shift;;
    --skip-postprocess) SKIP_PP="$2"; shift 2;;
    --fresh) FRESH=1; shift;;
    --dry-run) DRY=1; shift;;
    --xmx) XMX="$2"; shift 2;;
    --jvm-opts) JVMOPTS="$2"; shift 2;;
    --analyze-after) ANALYZE_RE="$2"; shift 2;;
    --fail-on-rejects) REJECTS_RE="$2"; shift 2;;
    -h|--help) sed -n 2,40p "$0"; exit 0;;
    *) echo "unknown option $1" >&2; exit 2;;
  esac
done
for v in PROD ITEMS UPROF; do
  [ -n "${!v}" ] || { echo "ABORT: --prod-db, --items-db and --userprofile-db are required" >&2; exit 2; }
done
[ -d "$MINE" ] || { echo "ABORT: mine dir $MINE not found" >&2; exit 2; }
LOGS="${LOGS:-$(dirname "$MINE")/logs/full_build}"
mkdir -p "$LOGS" || exit 2
export GRADLE_OPTS="${GRADLE_OPTS:--Xmx1g}"
JV="-Dorg.gradle.jvmargs=-Xmx$XMX${JVMOPTS:+ $JVMOPTS}"
cd "$MINE" || exit 2

# ---- guard ---------------------------------------------------------------------------------------------------------
guard() {
  local fail=0 seen=0 f k v e
  for f in "$HOME/.intermine/$NAME.properties" "$MINE/$NAME.properties"; do
    [ -f "$f" ] || continue
    seen=$((seen+1))
    for k in db.production db.common-tgt-items db.userprofile-production; do
      v=$(grep -E "^${k}\.datasource\.databaseName[[:space:]]*=" "$f" | tail -1 | cut -d= -f2- | tr -d ' \r')
      case $k in db.production) e=$PROD;; db.common-tgt-items) e=$ITEMS;; *) e=$UPROF;; esac
      if [ "$v" != "$e" ]; then echo "GUARD FAIL: $f $k.databaseName='$v' expected '$e'"; fail=1; fi
    done
  done
  [ $seen -gt 0 ] || { echo "GUARD FAIL: no properties file found"; fail=1; }
  [ $fail = 0 ] && echo "guard ok ($(date +%T))"
  return $fail
}

L() { echo "[$(date +%T)] $*" | tee -a "$LOGS/run.log"; }

if [ $FRESH = 1 ]; then
  for f in "$LOGS"/*.done; do [ -e "$f" ] && rm -f "$f"; done
  for f in "$LOGS"/*.log; do [ -e "$f" ] && mv "$f" "$f.old"; done
fi

# run_step <tag> <gradle args...> : one gradle call, tee'd, timed, must print BUILD SUCCESSFUL
run_step() {
  local tag=$1; shift
  [ -f "$LOGS/$tag.done" ] && { L "skip $tag (done)"; return 0; }
  guard || { L "ABORT: guard failed before $tag"; exit 3; }
  local start=$(date +%s) rc
  ./gradlew --no-daemon "$JV" "$@" 2>&1 < /dev/null | tee "$LOGS/$tag.log" > /dev/null
  rc=${PIPESTATUS[0]}
  echo "$tag rc=$rc $(( $(date +%s) - start ))s" | tee -a "$LOGS/timings.txt"
  if [ $rc -ne 0 ] || ! grep -q "BUILD SUCCESSFUL" "$LOGS/$tag.log"; then L "FAILED $tag (see $LOGS/$tag.log)"; exit 1; fi
  touch "$LOGS/$tag.done"
}

out=$(guard); rc=$?; echo "$out" | tee -a "$LOGS/run.log"
[ $rc -eq 0 ] || { L "ABORT: guard failed at start"; exit 3; }

# ---- bio-sources install and model ---------------------------------------------------------------------------------
if [ $SKIP_INSTALL = 0 ]; then
  [ -d "$BIO" ] || { L "ABORT: bio-sources dir $BIO not found"; exit 2; }
  L "bio-sources install"
  ( cd "$BIO" && ./gradlew --no-daemon install 2>&1 < /dev/null | tee "$LOGS/00a_bio_install.log" | tail -3 )
  grep -q "BUILD SUCCESSFUL" "$LOGS/00a_bio_install.log" || { L "FAILED bio-sources install"; exit 1; }
fi

L "model: :dbmodel:clean :dbmodel:build"
./gradlew --no-daemon "$JV" :dbmodel:clean :dbmodel:build 2>&1 < /dev/null | tee "$LOGS/00b_model.log" > /dev/null
grep -q "BUILD SUCCESSFUL" "$LOGS/00b_model.log" || { L "FAILED model build (see $LOGS/00b_model.log)"; exit 1; }

# class check: python reads the built model, the project.xml source types and every additions file
python3 -I - "$MINE" "$BIO" "$EXPECTED" <<'PY' | tee -a "$LOGS/run.log"
import glob, os, re, sys
import xml.etree.ElementTree as ET
mine, bio, expected = sys.argv[1], sys.argv[2], sys.argv[3]
model = os.path.join(mine, "dbmodel/build/resources/main/genomic_model.xml")
if not os.path.exists(model):
    print("MODEL CHECK FAIL: %s missing" % model); sys.exit(1)
built = {c.get("name") for c in ET.parse(model).getroot().iter("class")}
txt = re.sub(r"<!--.*?-->", "", open(os.path.join(mine, "project.xml")).read(), flags=re.S)
types = set(re.findall(r'<source\s+name="[^"]+"\s+type="([^"]+)"', txt))
files = set(glob.glob(os.path.join(mine, "dbmodel/resources/*additions*.xml")))
for t in types:
    files.update(glob.glob(os.path.join(bio, "*", "src", "main", "resources", t + "_additions.xml")))
    files.update(glob.glob(os.path.join(bio, "*", "src", "main", "resources", t.replace("-", "_") + "_additions.xml")))
declared = {}
for f in sorted(files):
    try:
        for c in ET.parse(f).getroot().iter("class"):
            declared.setdefault(c.get("name"), f)
    except ET.ParseError as e:
        print("MODEL CHECK FAIL: cannot parse %s: %s" % (f, e)); sys.exit(1)
missing = sorted(set(declared) - built)
print("model classes: %d built, %d declared by %d additions files" % (len(built), len(declared), len(files)))
if missing:
    print("MODEL CHECK FAIL: the built model lacks %s (stale model or missing source jar)" % ", ".join(missing))
    sys.exit(1)
if expected and int(expected) != len(built):
    print("MODEL CHECK FAIL: %d classes, expected %s" % (len(built), expected)); sys.exit(1)
print("model check ok")
PY
[ ${PIPESTATUS[0]} -eq 0 ] || { L "ABORT: model check failed"; exit 4; }

if [ $DRY = 1 ]; then L "dry run: stopping before builddb"; exit 0; fi

# ---- builddb and sources -------------------------------------------------------------------------------------------
run_step 00_builddb builddb

python3 -I - "$MINE/project.xml" > "$LOGS/source_order.txt" <<'PY'
import re, sys
import xml.etree.ElementTree as ET
t = re.sub(r"<!--.*?-->", "", open(sys.argv[1]).read(), flags=re.S)
t = re.sub(r"&[A-Za-z_0-9]+;", "X", t[t.index("<project"):])
for s in ET.fromstring(t).find("sources"):
    print(s.get("name"))
PY
# analyze_tracker : ANALYZE the tracker of the production database (the guard has just passed in run_step)
analyze_tracker() {
  local f="$HOME/.intermine/$NAME.properties"; [ -f "$f" ] || f="$MINE/$NAME.properties"
  g() { grep -E "^db.production.datasource.$1[[:space:]]*=" "$f" | tail -1 | cut -d= -f2- | tr -d ' \r'; }
  local host usr port; host=$(g serverName); usr=$(g user); port=$(g portNumber)
  PGPASSWORD=$(g password) psql -h "$host" ${port:+-p "$port"} -U "$usr" -d "$PROD" -v ON_ERROR_STOP=1 \
      -c "ANALYZE tracker" 2>&1 | tee -a "$LOGS/analyze.log" > /dev/null
  L "ANALYZE tracker rc=${PIPESTATUS[0]}"
}
# check_rejects <source> : exit 5 when the rejects file of the source (project.xml rejects.file) has content
check_rejects() {
  local rf
  rf=$(python3 -I - "$MINE/project.xml" "$1" <<'PY'
import re, sys
import xml.etree.ElementTree as ET
t = open(sys.argv[1]).read()
ents = dict(re.findall(r'<!ENTITY\s+(\w+)\s+"([^"]*)"', re.sub(r"<!--.*?-->", "", t, flags=re.S)))
t = re.sub(r"<!--.*?-->", "", t, flags=re.S)
t = re.sub(r"&(\w+);", lambda m: ents.get(m.group(1), "X"), t[t.index("<project"):])
for s in ET.fromstring(t).find("sources"):
    if s.get("name") == sys.argv[2]:
        for p in s.findall("property"):
            if p.get("name") == "rejects.file":
                print(p.get("location") or p.get("value"))
PY
)
  if [ -z "$rf" ]; then L "reject check: $1 has no rejects.file in project.xml"; exit 5; fi
  if [ -s "$rf" ]; then L "ABORT: $1 rejected objects, $rf is $(wc -c < "$rf") bytes (objects the converter could not convert are not in the mine)"; exit 5; fi
  L "reject check ok: $1 ($rf empty)"
}
n=0
while read -r src; do
  n=$((n+1)); tag="$(printf '%02d_%s' $n "$src")"
  ran=1; [ -f "$LOGS/$tag.done" ] && ran=0
  run_step "$tag" integrate -Psource="$src"
  if [ -n "$ANALYZE_RE" ] && [ $ran = 1 ] && echo "$src" | grep -Eq "$ANALYZE_RE"; then analyze_tracker; fi
  if [ -n "$REJECTS_RE" ] && [ $ran = 1 ] && echo "$src" | grep -Eq "$REJECTS_RE"; then check_rejects "$src"; fi
done < "$LOGS/source_order.txt"

# ---- post-processes (one JVM each) -----------------------------------------------------------------------------------
python3 -I - "$MINE/project.xml" > "$LOGS/pp_order.txt" <<'PY'
import re, sys
t = re.sub(r"<!--.*?-->", "", open(sys.argv[1]).read(), flags=re.S)
for m in re.finditer(r'<post-process\s+name="([^"]+)"', t):
    print(m.group(1))
PY
n=100
while read -r pp; do
  n=$((n+1))
  case ",$SKIP_PP," in *",$pp,"*) L "skip post-process $pp (--skip-postprocess)"; continue;; esac
  run_step "pp${n}_$pp" postprocess -Pprocess="$pp"
done < "$LOGS/pp_order.txt"

# ---- DataSet clean-up ------------------------------------------------------------------------------------------------
if [ ! -f "$LOGS/200_datasets.done" ]; then
  guard || { L "ABORT: guard failed before the DataSet SQL"; exit 3; }
  f="$HOME/.intermine/$NAME.properties"; [ -f "$f" ] || f="$MINE/$NAME.properties"
  g() { grep -E "^db.production.datasource.$1[[:space:]]*=" "$f" | tail -1 | cut -d= -f2- | tr -d ' \r'; }
  host=$(g serverName); usr=$(g user); port=$(g portNumber)
  PGPASSWORD=$(g password) psql -h "$host" ${port:+-p "$port"} -U "$usr" -d "$PROD" -v ON_ERROR_STOP=1 -1 \
      -v mine_url="$MINE_URL" -f "$MINE/support/scripts/build/post_build_datasets.sql" 2>&1 | tee "$LOGS/200_datasets.log"
  [ ${PIPESTATUS[0]} -eq 0 ] || { L "FAILED DataSet SQL"; exit 1; }
  touch "$LOGS/200_datasets.done"
fi
L "ALL_DONE"
cat "$LOGS/timings.txt"

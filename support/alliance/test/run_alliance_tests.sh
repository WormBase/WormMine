#!/bin/bash
# runs the four converters in the scratch container; logs to /tmp/alliance/out/<name>.txt
cd /tmp/alliance
CP=$(tr "\n" ":" < jars.txt)
J="java -Xmx6g -cp classes:res-orthologs:res-gene-descriptions:res-molecular-interactions:res-disease:$CP"
D=/tmp/alliance/data/9.2.0
run() { name=$1; cls=$2; in=$3; shift 3; $J RunAlliance model.xml org.intermine.bio.dataconversion.$cls $D/$in out/$name "$@" > out/$name.txt 2>&1; echo "$name rc=$?"; }
run orthologs AllianceOrthologsConverter ORTHOLOGY-ALLIANCE_COMBINED.tsv alliance.organisms=6239 alliance.partners="9606 10090 10116 7955 7227 4932"
run descriptions AllianceGeneDescriptionsConverter gene-descriptions.tsv alliance.organisms=6239 alliance.descriptionFields="goFunctionDescription goProcessDescription goComponentDescription doDescription expressionDescription orthologyDescription"
run interactions AllianceMolecularInteractionsConverter molecular-interactions.tsv alliance.organisms=6239 alliance.skipSources=wormbase
run disease AllianceDiseaseConverter disease-alliance.tsv alliance.organisms=6239 alliance.diseaseSources=Alliance

#!/bin/bash
# runs the two converters in the scratch container; logs to /tmp/alliance/out/<name>.txt
cd /tmp/alliance
CP=$(tr "\n" ":" < jars.txt)
J="java -Xmx6g -cp classes:res-gene-descriptions:res-disease:$CP"
D=/tmp/alliance/data/9.2.0
run() { name=$1; cls=$2; in=$3; shift 3; $J RunAlliance model.xml org.intermine.bio.dataconversion.$cls $D/$in out/$name "$@" > out/$name.txt 2>&1; echo "$name rc=$?"; }
run descriptions AllianceGeneDescriptionsConverter gene-descriptions.tsv alliance.organisms=6239 alliance.descriptionFields="goFunctionDescription goProcessDescription goComponentDescription doDescription expressionDescription orthologyDescription"
run disease AllianceDiseaseConverter disease-alliance.tsv alliance.organisms=6239 alliance.diseaseSources=Alliance

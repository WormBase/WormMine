#!/bin/bash
# runs the four converters in the scratch container; logs to /tmp/alliance/out/<name>.txt
# Property names are the ones of project.xml (alliance.organisms, alliance.partners, alliance.disease.sources,
# alliance.description.fields); RunAlliance turns each into the setter DynamicAttributeTask would call.
cd /tmp/alliance
CP=$(tr "\n" ":" < jars.txt)
J="java -Xmx6g -cp classes:res-orthologs:res-gene-symbols:res-gene-descriptions:res-disease:$CP"
D=/tmp/alliance/data/9.2.0
PARTNERS="9606 10090 10116 7955 7227 4932"
run() { name=$1; cls=$2; in=$3; shift 3; $J RunAlliance model.xml org.intermine.bio.dataconversion.$cls $D/$in out/$name "$@" > out/$name.txt 2>&1; echo "$name rc=$?"; }
run orthologs AllianceOrthologsConverter ORTHOLOGY-ALLIANCE_COMBINED.tsv alliance.organisms=6239 alliance.partners="$PARTNERS"
run gene-symbols AllianceGeneSymbolsConverter alliance-gene-symbols.tsv alliance.partners="$PARTNERS"
run descriptions AllianceGeneDescriptionsConverter gene-descriptions.tsv alliance.organisms=6239 alliance.description.fields="goFunctionDescription goProcessDescription goComponentDescription doDescription expressionDescription orthologyDescription"
run disease AllianceDiseaseConverter disease-alliance.tsv alliance.organisms=6239 alliance.disease.sources=Alliance

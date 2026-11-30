#!/usr/bin/perl

use strict;

# Prep of the WormBase Protein dump:
#  - <CDS>x</CDS> becomes <CDS>CDS:x</CDS> (the prefix of the CDS identifiers)
#  - Molecular_weight: WormBase gives kilodaltons (29.2), UniProt (uniprot-worm) gives daltons (29174) and
#    Protein.molecularWeight is an integer, so the value is written in daltons, rounded to an integer.

my ($infile_path,$outfile_path) = @ARGV;

open( my $infile, $infile_path) or die $infile_path.": $!";
open( my $outfile, '>'.$outfile_path) or die $outfile_path.": $!";

my $in_mw = 0;
while(<$infile>){
	s[<CDS>(.+?)</CDS>][<CDS>CDS:$1</CDS>];
	if (/<Molecular_weight>/) {
		$in_mw = 1;
	} elsif ($in_mw && m{^(\s*<Float>)\s*([0-9]*\.?[0-9]+(?:[eE][-+]?[0-9]+)?)\s*$}) {
		my $da = int($2 * 1000 + 0.5);
		$_ = "$1$da\n";
		$in_mw = 0;
	} elsif ($in_mw && /<\/Molecular_weight>/) {
		$in_mw = 0;
	}
	print $outfile $_;
}

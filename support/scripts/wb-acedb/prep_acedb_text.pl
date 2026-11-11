#!/usr/bin/perl
use strict;
use warnings;

=head1 NAME

prep_acedb_text.pl - make the text leaves of an AceDB XML dump parseable by the wormbase-acedb converter

=head1 SYNOPSIS

  perl prep_acedb_text.pl [--decode-entities] in.xml out.xml

Reads a WormBase AceDB XML dump (objects separated by blank lines) and writes the same objects with

=over

=item * the content of every <Text> and <Txt> element wrapped in CDATA,

=item * tag names that start with a digit spelled out (<2_point> becomes <two_point>), the form
the mapping files expect.

=back

This replaces the older per-class copies (prep_strain.pl, prep_transgene.pl, prep_expr_pattern.pl,
prep_interaction.pl, ...), which are the same program with one weakness: they closed the CDATA at the
first tag they met, so inline markup inside a text value ended it early and left an unbalanced tag
(Strain WBStrain00040512 "(delta5' <delta>3' PRE)", Transgene WBTransgene00026544 "&beta;<sub>2</sub>").

Here the CDATA ends at the first tag that starts a line (the next AceDB tag, such as
<Inferred_automatically>, or the closing </Text>) or at the closing </Text> or </Txt> of the same line.
Tags in the middle of a line are text. On the other objects the output is byte for byte the output of
the old scripts (checked for Strain: 63,900 objects, one differs).

=head1 OPTIONS

=over

=item --decode-entities

Decode HTML and XML character entities inside the CDATA (&amp; to &, &deg; to the degree sign, &#x30A; to
the character). AceDB dumps escape the text once; CDATA keeps that escaping literally, so a title with an
ampersand would load as "&amp;". Used for Expr_pattern (166 &amp; in 106 lines).

=back

=cut

use Getopt::Long qw(GetOptions);

my %strnum = (
    1 => "one", 2 => "two", 3 => "three", 4 => "four", 5 => "five",
    6 => "six", 7 => "seven", 8 => "eight", 9 => "nine", 0 => "zero",
);

my $decode = 0;
GetOptions('decode-entities' => \$decode) or usage();
usage() unless @ARGV == 2;
my ($infilename, $outfilename) = @ARGV;

if ($decode) {
    require HTML::Entities;
}

open(my $infile,  '<:raw', $infilename)  or die "$infilename: $!\n";
open(my $outfile, '>:raw', $outfilename) or die "$outfilename: $!\n";

my $buffer = '';
while (my $line = <$infile>) {
    if ($line eq "\n") {
        print $outfile process_paragraph($buffer), "\n";
        $buffer = '';
    }
    $buffer .= $line;
}
print $outfile process_paragraph($buffer) if $buffer ne q{} && $buffer ne "\n";
close($outfile) or die "$outfilename: $!\n";

sub cdata {
    my ($text) = @_;
    if ($decode) {
        utf8::decode($text);
        $text = HTML::Entities::decode_entities($text);
        utf8::encode($text);
    }
    $text =~ s/\]\]>/]]]]><![CDATA[>/g;
    return "<![CDATA[$text]]>";
}

sub process_paragraph {
    my ($pg) = @_;
    return $pg if $pg eq "\n";
    $pg =~ s{(<(Text|Txt)>)((?:.*?)(?:\n[ \t]*(?=<[A-Za-z_])|(?=</\2>)))}{$1 . cdata($3)}sge;
    $pg =~ s{(</?)(\d+)(\w*>)}{$1 . ($strnum{$2} // $2) . $3}sge;
    return $pg;
}

sub usage {
    die "Usage: $0 [--decode-entities] <infile> <outfile>\n";
}

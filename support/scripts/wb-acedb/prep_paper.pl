#!/usr/bin/perl
# Prep for Paper.xml (WormBase AceDB XML dump of the Paper class) before the wormbase-acedb converter.
# usage: perl prep_paper.pl Paper.xml PaperPrepped.xml [rejected_ids.txt]
#
# Why a dedicated prep: prep_RNAi.pl (CDATA up to the first tag) leaves 344 of 64,863 Paper objects
# unparseable, because titles carry inline markup (<i>, <sup>, <sub>, <font face=symbol>, stray </I>) and
# author names and titles carry raw '&' and HTML entities (&Ccedil;, &eacute, &#x3b2;).
# Line level:
#  1. text leaves <Text>/<Txt>/<LongText>x</..>, first line of <Txt>x / <Author>name:
#     strip inline formatting tags (i b u em sup sub super font strong), decode HTML/XML entities
#     (&#x3b2; -> U+03B2), NBSP/thin spaces -> space, drop zero-width chars, wrap in CDATA when the value
#     has & < >  (SICI DOIs contain <19::AID-TCM2>).
#  2. empty marker tags get their own name (<Valid></Valid> -> <Valid>Valid</Valid>), as in the other preps.
#  3. digit-leading tag names are spelled out (<2_point> -> <two_point>), as in the other preps.
#  3b. garbled gene ids 'WBGenectl-1 (WBGene00000830)' (3, all in WBPaper00060896) -> 'WBGene00000830'.
# Object level:
#  4. Status/Invalid objects (869, empty shells left by merges) are dropped and listed in the rejects file.
#  5. a PMID already used by an earlier Paper is removed from the later one (WBPaper00057192 repeats the PMID
#     of WBPaper00057157): two Publications with one pubMedId would merge into one object.
#  6. <Publication_type>X</Publication_type> is added before </Paper>: the single most specific value of the
#     Type tag(s); priority list below (a paper can carry up to 3 types; document order is not a ranking).
use strict;
use utf8;
use HTML::Entities qw(decode_entities);
my %num = (1=>"one",2=>"two",3=>"three",4=>"four",5=>"five",6=>"six",7=>"seven",8=>"eight",9=>"nine",0=>"zero");
my @prio = qw(Retraction_of_publication Retracted_publication Published_erratum Micropublication WormBook Method
  Interactive_tutorial Monograph Book Book_chapter Biography Interview Lectures Historical_article Editorial Letter
  News Comment Review Technical_report Congresses Gazette_article Meeting_abstract Journal_article Other);
my ($in, $out, $rej) = @ARGV;
die "usage: $0 in out [rejected_ids]\n" unless @ARGV >= 2;
open(my $i, '<:utf8', $in) or die "$in: $!";
open(my $o, '>:utf8', $out) or die "$out: $!";
my $r; if ($rej) { open($r, '>', $rej) or die "$rej: $!"; }

sub clean {
    my ($b, $strip) = @_;
    $b = decode_entities($b);   # first: some titles carry the tags escaped (Mg&lt;sup&gt;2+&lt;/sup&gt;)
    if ($strip) { $b =~ s{</?(?:i|b|u|em|sup|sub|super|font|strong)\b[^>]*>}{}gi; $b =~ s{<i/>}{}gi; }
    $b =~ s/[\x{a0}\x{2005}\x{2009}\x{202f}]/ /g;
    $b =~ s/[\x{200b}\x{ad}]//g;
    $b =~ s/\s+$//; $b =~ s/^\s+//;
    return $b;
}
sub wrap { my $b = shift; return $b =~ /[&<>]/ ? '<![CDATA[' . ($b =~ s/\]\]>/]]]]><![CDATA[>/gr) . ']]>' : $b; }

my (%pmid_owner, $dropped, $dedup, $kept) = ((), 0, 0, 0);
my @para;
sub flush_para {
    return unless @para;
    my $txt = join("\n", @para);
    @para = ();
    my ($id) = $txt =~ /^<Paper>(\S+)/;
    if ($txt =~ m{<Invalid>}) { $dropped++; print $r "$id\n" if $r; return; }
    if ($txt =~ m{(<Database_field>PMID\s*<Text>)(\d+)(</Text>\s*</Database_field>)}) {
        my $p = $2;
        if (exists $pmid_owner{$p} && $pmid_owner{$p} ne $id) {
            $txt =~ s{<Database_field>PMID\s*<Text>\d+</Text>\s*</Database_field>\s*}{};
            $dedup++; print STDERR "PMID $p kept on $pmid_owner{$p}, removed from $id\n";
        } else { $pmid_owner{$p} = $id; }
    }
    my ($tblock) = $txt =~ m{^  <Type>\n(.*?)^  </Type>}ms;
    if (defined $tblock) {
        my %t; $t{$1} = 1 while $tblock =~ m{^    <(\w+)>}mg;
        for my $p (@prio) { if ($t{$p}) { my $v = $p; $v =~ s/_/ /g; $txt =~ s{\n</Paper>\s*$}{\n  <Publication_type>$v</Publication_type>\n</Paper>}; last; } }
    }
    print $o $txt, "\n\n"; $kept++;
}
while (my $l = <$i>) {
    chomp $l;
    if ($l eq '') { flush_para(); next; }
    if ($l =~ m{^(\s*)<(Text|Txt|LongText)>(.*)</\2>\s*$}) {
        $l = "$1<$2>" . wrap(clean($3, 1)) . "</$2>";
    } elsif ($l =~ m{^(\s*)<(Text|Txt)>([^<].*)$}) {
        $l = "$1<$2>" . wrap(clean($3, 1));
    } elsif ($l =~ m{^(\s*)<Author>(.*?)(</Author>)?\s*$} && $2 ne '') {
        my ($ind, $name, $close) = ($1, $2, $3 // '');
        my $n = clean($name, 0); $n =~ s/\s+/ /g;    # 184 names have a double space ("Stobart  AK")
        $l = "$ind<Author>" . wrap($n) . $close;
    } elsif ($l =~ m{^(\s*)<(\w+)>([^<]*[&][^<]*)</\2>\s*$}) {
        $l = "$1<$2>" . wrap(clean($3, 0)) . "</$2>";
    }
    # 3 gene ids in WBPaper00060896 are 'WBGenectl-1 (WBGene00000830)': keep the WBGene id
    $l =~ s{(<Gene>)WBGene\S+ \((WBGene\d+)\)}{$1$2};
    $l =~ s/(<\/?)(\d+)(\w*>)/$1$num{$2}$3/g;
    $l =~ s/<(\w+)><\/\1>/<$1>$1<\/$1>/g;
    push @para, $l;
}
flush_para();
print STDERR "kept $kept, dropped invalid $dropped, duplicate PMIDs removed $dedup\n";

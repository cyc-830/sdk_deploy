use strict;
use warnings;
my $output = shift @ARGV;
my (%files_per_name, @contents, @names);
for my $path (@ARGV) {
    open my $src, '<', $path or die "$path: $!";
    my @lines = <$src>;
    my %local;
    for my $line (@lines) {
        next unless $line =~ /^static\s/;
        $line =~ /^static\s+.+?\b([A-Za-z_]\w*)\s*(?:\[|=|;|\()/
            or die "$path: unsupported private declaration: $line";
        $local{$1} = 1;
    }
    $files_per_name{$_}++ for keys %local;
    push @names, [sort keys %local];
    push @contents, \@lines;
}

open my $out, '>', "$output.tmp" or die $!;
for my $i (0 .. $#ARGV) {
    (my $path = $ARGV[$i]) =~ s/([\\"])/\\$1/g;
    my @overlap = grep { $files_per_name{$_} > 1 } @{$names[$i]};
    my $enter = join '', map {
        "#pragma push_macro(\"$_\")\n#undef $_\n#define $_ s10_description_${i}_$_\n"
    } @overlap;
    my $leave = join '', map { "#pragma pop_macro(\"$_\")\n" } reverse @overlap;
    # Map private objects only within their own C source. Header includes
    # see their original environment, and stringizing macros keep the caller's spelling.
    print $out $enter, "#line 1 \"$path\"\n";
    my $line_number = 0;
    for my $line (@{$contents[$i]}) {
        ++$line_number;
        if ($line =~ /^\s*\#\s*include\b/) {
            print $out $leave, "#line $line_number \"$path\"\n", $line,
                $enter, '#line ', $line_number + 1, " \"$path\"\n";
        } else {
            print $out $line;
        }
    }
    print $out "\n", $leave;
}
close $out or die "$output.tmp: $!";
rename "$output.tmp", $output or die "$output: $!";

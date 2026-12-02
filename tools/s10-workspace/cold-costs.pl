use strict;
use warnings;
use File::Compare qw(compare);
use File::Temp qw(tempfile);

my $manifest = shift or die "expected a Ninja build manifest\n";
open my $input, '<', $manifest or die "$manifest: $!";
my ($output, $temporary) = tempfile("$manifest.XXXXXX", UNLINK => 1);
while (my $line = <$input>) {
    next if $line =~ /^  cold_cost_ms = /;  # Allow a second build in this tree.
    print {$output} $line;
    next unless $line =~ /^build (\S+).*?: (\w+)(?: |$)/;
    my ($target, $rule) = ($1, $2);
    next if $rule eq 'phony';
    $target =~ s/:$//;
    my $cost = 100;
    if ($target =~ m{(?:s10_policy_template|rl_deploy)\.dir/(?:main\.cpp|.*s10_sensors\.cpp)\.o$}) {
        $cost = 20000;
    } elsif ($target =~ m{(?:s10_policy_template|rl_deploy)\.dir/(?:.*s10_hardware\.cpp|.*dds_command_subscriptions\.cpp|Unity/unity_control_cxx\.cxx)\.o$}) {
        $cost = 18500;
    } elsif ($rule =~ /^CXX_COMPILER/) {
        $cost = 1200;
    } elsif ($rule =~ /^C_COMPILER/) {
        $cost = 400;
    } elsif ($rule =~ /LIBRARY_LINKER|EXECUTABLE_LINKER/) {
        $cost = 200;
    } elsif ($target =~ /egg-info/) {
        $cost = 700;
    }
    print {$output} "  cold_cost_ms = $cost\n";
}
close $output or die "$temporary: $!";
close $input or die "$manifest: $!";
my $different = compare($manifest, $temporary);
die "cannot compare $manifest and $temporary: $!" if $different == -1;
if ($different) {
    chmod((stat $manifest)[2] & 0777, $temporary) or die "$temporary: $!";
    rename $temporary, $manifest or die "$manifest: $!";
}

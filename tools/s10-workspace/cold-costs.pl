use strict;
use warnings;
use Fcntl qw(O_CREAT O_EXCL O_WRONLY);

sub read_costs {
    my ($path) = @_;
    my %costs;
    return %costs unless -f $path;
    open my $file, '<', $path or die "$path: $!";
    while (<$file>) {
        chomp;
        my ($target, $ms) = split /\t/, $_, 2;
        $costs{$target} = $ms if defined $ms && $ms =~ /^[1-9][0-9]*$/;
    }
    close $file or die "$path: $!";
    return %costs;
}

sub write_file {
    my ($path, $contents) = @_;
    my $mode = 0600;
    if (-f $path) {
        open my $previous, '<', $path or die "$path: $!";
        my $old = do { local $/; <$previous> } // '';
        $mode = (stat $previous)[2] & 0777;
        close $previous or die "$path: $!";
        return if $old eq $contents;
    }
    my $temporary = "$path.tmp.$$";
    sysopen my $file, $temporary, O_WRONLY | O_CREAT | O_EXCL, $mode or die "$temporary: $!";
    print {$file} $contents or die "$temporary: $!";
    close $file or die "$temporary: $!";
    rename $temporary, $path or die "$path: $!";
}

my $record = @ARGV && $ARGV[0] eq '--record' && shift;
my ($input, $history) = @ARGV;
die "expected a Ninja manifest or log and a timing history path\n" unless defined $history;
my %costs = read_costs($history);
my $build_dir = $input =~ m{/} ? ($input =~ s{/[^/]+$}{}r) : '.';

if ($record) {
    # Ninja supplies timings for generated files and links. Keep CPU measurements
    # for compiler jobs, which are portable across runs with different occupancy.
    my %edges;
    open my $manifest, '<', "$build_dir/build.ninja" or die "$build_dir/build.ninja: $!";
    while (<$manifest>) {
        $edges{$1} = 1 if /^build (\S+).*?: (\w+)(?: |$)/ && $2 ne 'phony' && substr($1, 0, 1) ne '/';
    }
    close $manifest or die "$build_dir/build.ninja: $!";
    %costs = map { $_ => $costs{$_} } grep { $edges{$_} } keys %costs;
    if (-f $input) {
        open my $log, '<', $input or die "$input: $!";
        while (<$log>) {
            chomp;
            my ($start, $end, undef, $target) = split /\t/;
            next unless defined $target && $start =~ /^[0-9]+$/ && $end > $start;
            $target =~ s{^\Q$build_dir\E/}{};
            next unless $edges{$target};
            next if $target =~ /\.o$/ && exists $costs{$target};
            $costs{$target} = $end - $start;
        }
        close $log or die "$input: $!";
    }
    if (defined(my $dir = $ENV{S10_WORKSPACE_CPU_TIMES})) {
        opendir my $entries, $dir or die "$dir: $!";
        for my $file (grep { /^slot-[0-9]+\.tsv$/ } readdir $entries) {
            my %measured = read_costs("$dir/$file");
            @costs{keys %measured} = values %measured;
        }
        closedir $entries or die "$dir: $!";
    }
    write_file($history, join '', map { "$_\t$costs{$_}\n" } sort keys %costs);
    exit;
}

open my $manifest, '<', $input or die "$input: $!";
my $graph = do { local $/; <$manifest> };
close $manifest or die "$input: $!";
$graph =~ s/^pool s10_adaptive_fast\n  depth = 3\n\n//m;
$graph =~ s/^  (?:cold_cost_ms = .+|pool = s10_adaptive_fast)\n//mg;
my @blocks = split /(?=^build )/m, $graph;
my %long;
for my $block (@blocks) {
    next unless $block =~ /^build (\S+).*?: (\w+)(?: |$)/;
    my ($target, $rule) = ($1, $2);
    next if $rule eq 'phony';
    my $default = 100;
    if ($target =~ m{(?:s10_policy_template|rl_deploy)\.dir/(?:main\.cpp|.*s10_sensors\.cpp|Unity/unity_control_cxx\.cxx)\.o$}) {
        $default = 20000;
    } elsif ($target =~ m{(?:s10_policy_template|rl_deploy)\.dir/(?:.*s10_hardware\.cpp|.*dds_command_subscriptions\.cpp)\.o$}) {
        $default = 15700;
    } elsif ($rule =~ /^CXX_COMPILER/) {
        $default = 1200;
    } elsif ($rule =~ /^C_COMPILER/) {
        $default = 400;
    } elsif ($rule =~ /LIBRARY_LINKER|EXECUTABLE_LINKER/) {
        $default = 200;
    } elsif ($target =~ /egg-info/) {
        $default = 700;
    }
    my $cost = $costs{$target} // $default;
    $block =~ s/^([^\n]*\n)/$1  cold_cost_ms = $cost\n/;
    $long{$target} = $cost if $rule =~ /^C(?:XX)?_COMPILER/ && $cost >= 5000;
}

my $slots = "$build_dir/.s10-cpu-slots";
if (exists $ENV{S10_WORKSPACE_BUSY_CORE_SHARE} && -d $slots) {
    my @longest = sort { $long{$b} <=> $long{$a} || $a cmp $b } keys %long;
    my %role = map { $_ => 'fast' } @longest;
    # Compare finishing the fourth object on the busy core against waiting for
    # the first of the three faster cores and then compiling it there.
    if (@longest >= 4) {
        my ($third, $fourth) = @longest[2, 3];
        my $share = $ENV{S10_WORKSPACE_BUSY_CORE_SHARE};
        if (100 * $long{$fourth} <= $share * ($long{$third} + $long{$fourth})) {
            $role{$fourth} = 'busy';
        }
    }
    for my $block (@blocks) {
        next unless $block =~ /^build (\S+).*?: \w+(?: |$)/ && ($role{$1} // '') eq 'fast';
        next if $block =~ /^  pool = /m;
        $block =~ s/^([^\n]*\n)/$1  pool = s10_adaptive_fast\n/;
    }
    unshift @blocks, "pool s10_adaptive_fast\n  depth = 3\n\n";
    write_file("$slots/task-roles.tsv", join '', map { "$_\t$role{$_}\n" } @longest);
    for my $target (@longest) {
        printf "S10 task %-4s %5d ms %s\n", $role{$target}, $long{$target}, $target;
    }
}
write_file($input, join '', @blocks);

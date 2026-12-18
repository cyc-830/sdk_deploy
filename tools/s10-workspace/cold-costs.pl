use strict;
use warnings;
use Fcntl qw(O_CREAT O_EXCL O_WRONLY);
use Digest::SHA qw(sha1_hex);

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
my $build_dir = $input =~ m{/} ? ($input =~ s{/[^/]+$}{}r) : '.';
my $dir = $ENV{S10_WORKSPACE_CPU_TIMES};
my $path = "$build_dir/build.ninja";
open my $manifest, '<', $path or die "$path: $!";
my $graph = do { local $/; <$manifest> };
close $manifest or die "$path: $!";

# Bump the profile when the composition of the long jobs changes without
# renaming the objects. Don't reuse older wall times as compiler CPU times.
my $shared_metrics = $graph =~ m{^build (?:\S*/)?s10_control\.dir/Unity/unity_sensors_cxx\.cxx\.o:}m;
my @profile = ($shared_metrics ? 's10-control-v5' : 's10-control-v4', $graph =~ /^  (?:FLAGS|DEFINES) = (.*)$/mg);
s{ -wrapper \S*/s10-cc1plus-allocator,(?:\S*/)?}{ -wrapper } for @profile;
if (open my $cache, '<', "$build_dir/CMakeCache.txt") {
    while (<$cache>) {
        push @profile, $_ if /^CMAKE_(?:C|CXX)_COMPILER:|^CMAKE_BUILD_TYPE:/;
    }
}
my $header = "# s10-task-times-v2\t" . sha1_hex(join "\n", @profile) . "\n";
my (%costs, %front);
if (-f $history) {
    open my $file, '<', $history or die "$history: $!";
    if ((<$file> // '') eq $header) {
        while (<$file>) {
            chomp;
            my ($target, $ms, $cc1) = split /\t/;
            next unless defined $ms && $ms =~ /^[1-9][0-9]*$/;
            $costs{$target} = $ms;
            $front{$target} = $cc1 if defined $cc1 && $cc1 =~ /^[1-9][0-9]*$/ && $cc1 <= $ms;
        }
    } elsif (!$record) {
        print "S10 timing profile changed, using calibrated CPU times\n";
    }
    close $file or die "$history: $!";
}

if ($record) {
    my %edges;
    while ($graph =~ /^build (\S+).*?: (\w+)(?: |$)/mg) {
        $edges{$1} = 1 if $2 ne 'phony' && substr($1, 0, 1) ne '/';
    }
    # The log can contain past builds. Only read new generator and linker
    # entries. A replacement or compacted log is a fresh snapshot.
    if (-f $input) {
        open my $log, '<', $input or die "$input: $!";
        if (defined $dir && open my $mark, '<', "$dir/log-start") {
            my ($ino, $bytes) = split ' ', <$mark>;
            my @stat = stat $log;
            seek($log, $bytes, 0) if $ino == $stat[1] && $bytes <= $stat[7];
        }
        while (<$log>) {
            chomp;
            my ($start, $end, undef, $target) = split /\t/;
            next unless defined $target && $start =~ /^[0-9]+$/ && $end > $start;
            next if $target =~ /\.o$/;
            $target =~ s{^\Q$build_dir\E/}{};
            $costs{$target} = $end - $start if $edges{$target};
        }
        close $log or die "$input: $!";
    }
    # The launcher measures the whole compiler tree. GCC -time supplies
    # cc1plus separately, a subset of that total, never an extra charge.
    if (defined $dir) {
        for my $slot (0..7) {
            next unless open my $file, '<', "$dir/slot-$slot.tsv";
            while (<$file>) {
                chomp;
                my ($target, $ms) = split /\t/;
                next unless defined $ms && $ms =~ /^[1-9][0-9]*$/ && $edges{$target};
                $costs{$target} = $ms;
                delete $front{$target};
            }
        }
        if (open my $plan, '<', "$dir/plan.tsv") {
            while (<$plan>) {
                my ($target, $slot) = split /\t/;
                next unless open my $timing, '<', "$dir/gcc-$slot.time";
                while (<$timing>) {
                    next unless /^([\d.,eE+-]+) ([\d.,eE+-]+) .*\/cc1plus /;
                    my ($user, $sys) = ($1, $2);
                    tr/,/./ for $user, $sys;
                    my $ms = int(1000 * ($user + $sys) + 0.5);
                    $front{$target} = $ms if $ms && $ms <= ($costs{$target} // 0);
                }
            }
        }
    }
    my @targets = sort grep { $edges{$_} } keys %costs;
    write_file($history, $header . join('', map {
        "$_\t$costs{$_}" . (exists $front{$_} ? "\t$front{$_}" : '') . "\n"
    } @targets)) if @targets;
    exit;
}
if (defined $dir && -f "$build_dir/.ninja_log") {
    my @stat = stat "$build_dir/.ninja_log";
    write_file("$dir/log-start", "$stat[1] $stat[7]\n");
}
$graph =~ s/^pool s10_adaptive_fast\n  depth = 3\n\n//m;
$graph =~ s/^  (?:cold_cost_ms = .+|pool = s10_adaptive_fast)\n//mg;
my @blocks = split /(?=^build )/m, $graph;
# Cold CPU milliseconds on RK3588 with GCC 13.3 and typed rclcpp subscriptions.
# Hardware, node setup and key feedback share one group. The entry no longer builds the concrete ROS types.
my %application_ms = (
    'main.cpp.o'                     => 20800,
    'unity_control_cxx.cxx.o'        => $shared_metrics ? 21150 : 22250,
    'unity_sensors_cxx.cxx.o'        => 20100,
    # Fallback for non-grouped builds.
    's10_sensors.cpp.o'              => 20450,
    'dds_command.cpp.o'              => $shared_metrics ? 18750 : 20350,
    's10_policy_gains.cpp.o'         => 110,
    's10_hardware.cpp.o'             => 19900,
    'dds_key_callback.cpp.o'         => 6700,
    'qw_connections.cpp.o'           => 7650,
    's10_control_parameters.cpp.o'   => 3250,
);
# Per-backend defaults for Jazzy Unity builds; other graphs use the rule cost.
my %rosidl_ms = (
    generator_py               => 745,
    typesupport_c              => 105,
    typesupport_cpp            => 740,
    typesupport_fastrtps_c     => 1420,
    typesupport_fastrtps_cpp   => 1800,
    typesupport_introspection_c   => 170,
    typesupport_introspection_cpp => 1160,
);
# Driver and assembly CPU ms from a cold full build of this profile.
my %tail_ms = (
    's10_hardware.cpp.o'             => 250,
    'dds_key_callback.cpp.o'         => 15,
    'unity_control_cxx.cxx.o'        => $shared_metrics ? 280 : 290,
    'main.cpp.o'                     => 230,
    'unity_sensors_cxx.cxx.o'        => 350,
    's10_sensors.cpp.o'              => 350,
    'dds_command.cpp.o'              => $shared_metrics ? 330 : 350,
);
my %long;
for my $block (@blocks) {
    next unless $block =~ /^build (\S+).*?: (\w+)(?: |$)/;
    my ($target, $rule) = ($1, $2);
    next if $rule eq 'phony';
    my $default = 100;
    if ($target =~ m{(?:s10_control|rl_deploy)\.dir/(?:.*/)?([^/]+\.o)$} && exists $application_ms{$1}) {
        $default = $application_ms{$1};
    } elsif ($target =~ m{drdds__rosidl_(\w+)\.dir/Unity/unity_0_.*\.o$} && exists $rosidl_ms{$1}) {
        $default = $rosidl_ms{$1};
    } elsif ($target =~ m{drdds__rosidl_generator_c\.dir/Unity/unity_([01])_c\.c\.o$}) {
        $default = $1 ? 195 : 415;
    } elsif ($target =~ m{drdds__rosidl_generator_c\.dir/.+\.c\.o$}) {
        $default = 100;
    } elsif ($target =~ m{drdds_s__rosidl_typesupport_.*\.c\.o$}) {
        $default = 295;
    } elsif ($rule =~ /^CXX_COMPILER/) {
        $default = 1200;
    } elsif ($rule =~ /^C_COMPILER/) {
        $default = 400;
    } elsif ($rule =~ /LIBRARY_LINKER|EXECUTABLE_LINKER/) {
        $default = $target =~ /^drdds\// ? 75 : 125;
    } elsif ($target =~ /egg-info/) {
        $default = 700;
    }
    my $cost = $costs{$target} // $default;
    $block =~ s/^([^\n]*\n)/$1  cold_cost_ms = $cost\n/;
    $long{$target} = $cost if $rule =~ /^C(?:XX)?_COMPILER/ && $cost >= 5000;
}

if (exists $ENV{S10_WORKSPACE_SPEEDS} && -d "$build_dir/.s10-cpu-slots") {
    # Pairing longest work with fastest cores minimizes the latest finish
    # for a simultaneous four-job wave. Ninja still enforces the real DAG.
    my @cores = split ' ', $ENV{S10_WORKSPACE_CPU_ORDER};
    my @longest = sort { $long{$b} <=> $long{$a} || $a cmp $b } keys %long;
    my @plan;
    for my $slot (0 .. 3) {
        last unless defined $longest[$slot];
        my $target = $longest[$slot];
        my ($file) = $target =~ m{([^/]+)$};
        my $cc1 = $front{$target} // ($long{$target} - ($tail_ms{$file} // 0));
        push @plan, "$target\t$slot\t$long{$target}\t$cc1\n";
        printf "S10 task CPU %d %5d ms %s\n", $cores[$slot], $long{$target}, $target;
    }
    write_file("$ENV{S10_WORKSPACE_CPU_TIMES}/plan.tsv", join '', @plan);
}
write_file($input, join '', @blocks);

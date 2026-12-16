use strict;
use warnings;
use Fcntl qw(:flock);
use Time::HiRes qw(clock_gettime CLOCK_MONOTONIC sleep);
use List::Util qw(max min);
my $ticks;

sub now { clock_gettime(CLOCK_MONOTONIC) }

# Linux schedstat v15+ counts actual CPU run time in nanoseconds.
sub sample {
    my %busy;
    if (open my $stat, '<', '/proc/schedstat') {
        while (<$stat>) {
            next unless /^cpu([4-7]) /;
            $busy{$1} = (split)[7] / 1e9;
        }
    }
    return { time => now(), busy => \%busy } if keys(%busy) == 4;
    require POSIX;
    $ticks //= POSIX::sysconf(POSIX::_SC_CLK_TCK());
    open my $stat, '<', '/proc/stat' or die "Cannot sample CPU load: $!";
    while (<$stat>) {
        next unless /^cpu([4-7]) /;
        my @jiffies = split;
        $busy{$1} = ($jiffies[1] + $jiffies[2] + $jiffies[3] +
                     $jiffies[6] + $jiffies[7] + $jiffies[8]) / $ticks;
    }
    return { time => now(), busy => \%busy };
}

sub free_share {
    my ($start, $end, $cpu) = @_;
    my $used = $end->{busy}{$cpu} - $start->{busy}{$cpu};
    return max(0, min(1, 1 - $used / ($end->{time} - $start->{time})));
}

if ($ARGV[0] eq '--sample') {
    # Yield once so the process startup is accounted before the sample.
    sleep 0.001;
    my $start = sample();
    # Keep the initial probe off the isolated compiler cores and short
    # enough to leave room for reading and annotating the Ninja graph.
    sleep 0.020;
    my $end = sample();
    my %speed = map { $_ => int(100 * free_share($start, $end, $_) + 0.5) } 4..7;
    my @order = sort { $speed{$b} <=> $speed{$a} } (5, 6, 7, 4);
    print "@order|@speed{4..7}\n";
    exit;
}

my ($slots, $hz, $parent) = @ARGV;
my $dir = $ENV{S10_WORKSPACE_CPU_TIMES};
my @cpu = split ' ', $ENV{S10_WORKSPACE_CPU_ORDER};
my %speed;
@speed{4..7} = map { $_ / 100 } split ' ', $ENV{S10_WORKSPACE_SPEEDS};
my (%phase, %name, %budget);
open my $plan, '<', "$dir/plan.tsv" or die "$dir/plan.tsv: $!";
while (<$plan>) {
    chomp;
    my ($target, $slot, $total, $front) = split /\t/;
    ($name{$slot} = $target) =~ s{.*/}{};
    $budget{$slot} = $total / 1000;
    $phase{$slot} = max(0, $total - $front) / 1000;
}
close $plan;
my $period = 1 / $hz;
my $started = now();
$| = 1;
$SIG{TERM} = sub { exit };
open my $events, '<&=6' or die "Cannot read job events: $!";
my $read_set = '';
vec($read_set, fileno($events), 1) = 1;

# The wrapper execs cc1plus without changing PID. Match the parent and
# start tick too, so completed jobs and recycled process IDs are ignored.
sub frontend {
    my ($slot) = @_;
    open my $file, '<', "$dir/active-$slot" or return;
    my $line = <$file>;
    return unless defined $line;
    my ($id, $pid, @registered) = split ' ', $line;
    return unless defined $id && exists $budget{$id};
    return unless @registered >= 21 && $pid =~ /^\d+$/;
    open my $stat, '<', "/proc/$pid/stat" or return;
    my @current = split ' ', scalar(<$stat> // '');
    return unless @current >= 22 && $current[1] eq '(cc1plus)' &&
        $current[3] == $registered[2] && $current[21] == $registered[20];
    open my $sched, '<', "/proc/$pid/schedstat" or return;
    my ($ns) = split ' ', scalar(<$sched> // '');
    return unless defined $ns;
    my $elapsed = $ns / 1e9;
    # Only cc1plus is movable. Its driver and assembler have their own
    # CPU budget. Keep that tail even if the frontend overruns its estimate.
    my $tail = $phase{$id};
    my $remaining = max(0, $budget{$id} - $tail - $elapsed);
    return { pid => $pid, ran => $elapsed, front => $remaining,
             name => $name{$id}, tail => $tail, left => $remaining + $tail };
}

sub move_job {
    my ($slot, $expected, $destination) = @_;
    return 1 unless $expected;
    my $job = frontend($slot) or return 0;
    return 0 unless $job->{pid} == $expected->{pid};
    return system('taskset', '-pc', $destination, $job->{pid}) == 0;
}

my %previous;
my %observed;
my %constrained;
my $before = sample();
my $next_tick = $before->{time} + $period;
my $cooldown = 0;
my $pending = '';
while (getppid() == $parent) {
    my $ready = $read_set;
    if (select($ready, undef, undef, max(0, $next_tick - now())) > 0) {
        sysread $events, my $message, 4096;
    }
    my $tick = now() >= $next_tick;
    my $after = $tick ? sample() : undef;
    my (%jobs, %free);
    for my $slot (0..3) {
        open my $lock, '>>', "$slots/slot-$slot" or next;
        if (flock($lock, LOCK_EX | LOCK_NB)) {
            $free{$slot} = $lock;
        } elsif (my $job = frontend($slot)) {
            $jobs{$slot} = $job;
        }
        next unless $tick;
        my $core = $cpu[$slot];
        my $last = $previous{$slot};
        if ($jobs{$slot} && $last && $last->{pid} == $jobs{$slot}{pid}) {
            # For a running job measure its delivered share directly. Total CPU
            # occupancy includes the build itself and cannot tell us this.
            my $delta = $jobs{$slot}{ran} - $last->{ran};
            my $share = min(1, max(0, $delta / ($after->{time} - $before->{time})));
            # Account for sampling jitter without carrying a previous job's rate.
            $speed{$core} = ($observed{$slot} // 0) == $jobs{$slot}{pid}
                ? 0.7 * $share + 0.3 * $speed{$core} : $share;
            $observed{$slot} = $jobs{$slot}{pid};
            # One slow interval may just be CPU accounting lag on an isolated
            # core. Keep a recently released slot from triggering a false move.
            if ($speed{$core} <= 0.75) {
                ++$constrained{$slot};
            } else {
                delete $constrained{$slot};
            }
        } else {
            delete $constrained{$slot};
            delete $observed{$slot};
            $speed{$core} = free_share($before, $after, $core) if $free{$slot} && !$last;
        }
    }
    if ($tick) {
        %previous = %jobs;
        $before = $after;
        $next_tick = $after->{time} + $period;
    }
    next unless %jobs;

    my @rate = map { max(0.05, $speed{$_}) } @cpu;
    my @finish = map { $jobs{$_} ? $jobs{$_}{left} / $rate[$_] : 0 } 0..3;
    if ($tick) {
        for my $i (sort keys %jobs) {
            next unless ($observed{$i} // 0) == $jobs{$i}{pid};
            printf "%.2fs CPU %d %s ran=%.3f front_left=%.3f tail=%.3f share=%.2f eta=%.2f\n",
                now() - $started, $cpu[$i], $jobs{$i}{name}, $jobs{$i}{ran},
                $jobs{$i}{front}, $jobs{$i}{tail}, $rate[$i], $finish[$i];
        }
    }
    next if now() < $cooldown;
    my $current = max(@finish);
    my ($from, $to, $best) = (undef, undef, $current);
    for my $i (sort keys %jobs) {
        # A newly started job cannot inherit the measured speed of the
        # generator that occupied its slot during the previous interval.
        next unless ($observed{$i} // 0) == $jobs{$i}{pid};
        next if $jobs{$i}{front} < 0.5;
        for my $j (0..3) {
            next unless $free{$j} || $jobs{$j};
            next if $jobs{$j} && ($observed{$j} // 0) != $jobs{$j}{pid};
            # Let an almost-finished peer release its slot instead of slowing
            # its final stage down with an unnecessary two-way swap.
            next if $jobs{$j} && $jobs{$j}{front} < 0.5;
            next if $rate[$j] - $rate[$i] < 0.25;
            next if $free{$j} && ($constrained{$i} // 0) < 2;
            my @trial = @finish;
            $trial[$j] = $jobs{$i}{left} / $rate[$j];
            $trial[$i] = $jobs{$j} ? $jobs{$j}{left} / $rate[$i] : 0;
            # A swap moves two working sets. Charge a conservative
            # fraction of a second before applying the existing gain gate.
            my $latest = max(@trial) + ($jobs{$j} ? 0.10 : 0.05);
            ($from, $to, $best) = ($i, $j, $latest) if $latest < $best;
        }
    }
    # Ignore small changes. For a live swap require two consecutive samples.
    if (!defined $from || $current - $best < max(0.5, 0.08 * $current)) {
        $pending = '' if $tick;
        next;
    }
    if ($jobs{$to}) {
        next unless $tick;
        my $pair = "$jobs{$from}{pid}:$jobs{$to}{pid}";
        if ($pair ne $pending) {
            $pending = $pair;
            next;
        }
    }
    next unless move_job($from, $jobs{$from}, $cpu[$to]);
    if (!move_job($to, $jobs{$to}, $cpu[$from])) {
        move_job($from, $jobs{$from}, $cpu[$from]);
        next;
    }
    printf "%.2fs %s CPU %s -> %s predicted tail %.2fs -> %.2fs\n",
        now() - $started, $jobs{$to} ? 'swap' : 'move', $cpu[$from], $cpu[$to], $current, $best;
    @cpu[$from, $to] = @cpu[$to, $from];
    open my $map, '>', "$dir/mapping.tmp" or die "$!";
    print {$map} "@cpu\n";
    close $map or die "$!";
    rename "$dir/mapping.tmp", "$dir/mapping" or die "$!";
    delete @previous{$from, $to};
    delete @observed{$from, $to};
    delete @constrained{$from, $to};
    $pending = '';
    $cooldown = now() + 2;
}

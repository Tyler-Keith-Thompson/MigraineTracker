#!/usr/bin/perl
# Runs a simulator test's xcodebuild for test_runner.template.sh: under the simulator's run lock,
# passing its output through as it comes, and stopping it when it can't end on its own.
#
#   supervise.pl --lock FILE --lock-wait SECONDS --grace SECONDS --silence SECONDS
#     --footprint-limit BYTES --footprint-interval SECONDS --udid UDID --host-executable NAME
#     [--host-bundle-id ID] -- COMMAND...
#
# - The lock: one run per simulator at a time, waited for up to --lock-wait seconds. A hosted run
#   (--host-bundle-id) first uninstalls its host under the lock; the template says why.
# - The grace: xcodebuild never exits on its own once Swift Testing's last line, "Test run with N
#   tests ... passed|failed after", is out, so it has --grace seconds more, then is stopped, and this
#   exits 0 for the log to decide the result.
# - The watchdog: a run that prints nothing for --silence seconds, or whose test host's footprint
#   passes --footprint-limit bytes (measured every --footprint-interval seconds), is stopped, test
#   host and xcodebuild, and this exits 124 after saying which test started last and the host's
#   footprint. On CI's runner (3 cores, 7 GB) a test host that never ended starved the VM until
#   GitHub lost the runner, before Bazel's timeout could fire (run 51566589959).
#
# The test host is the process named --host-executable whose parent's command line names --udid:
# launchd_sim, which launches every process of the simulator, runs from the device's directory.
use strict;
use warnings;
use Fcntl qw(:flock);
use Getopt::Long qw(GetOptions);
use IO::Select;
use POSIX qw(WNOHANG);

my %option = ("host-bundle-id" => "");
GetOptions(\%option, "lock=s", "lock-wait=i", "grace=i", "silence=i", "footprint-limit=i",
  "footprint-interval=i", "udid=s", "host-executable=s", "host-bundle-id=s")
  or die "error: unknown option to supervise.pl\n";
for my $name ("lock", "lock-wait", "grace", "silence", "footprint-limit", "footprint-interval", "udid", "host-executable") {
  die "error: supervise.pl needs --$name\n" unless defined $option{$name};
}
my @command = @ARGV;
die "error: supervise.pl needs a command after --\n" unless @command;

open(my $handle, ">>", $option{lock}) or die "error: cannot open the simulator lock $option{lock}: $!\n";
my $deadline = time + $option{"lock-wait"};
until (flock($handle, LOCK_EX | LOCK_NB)) {
  die "error: waited $option{'lock-wait'}s for $option{lock}: another run holds the simulator\n" if time >= $deadline;
  sleep 1;
}
if ($option{"host-bundle-id"} ne "") {
  system("xcrun", "simctl", "uninstall", $option{udid}, $option{"host-bundle-id"}) == 0
    or die "error: could not uninstall the earlier test host $option{'host-bundle-id'} from the simulator $option{udid}\n";
}

# The test host's process, or undef while it isn't running.
sub host_pid {
  my (%command, %parent);
  for (`/bin/ps -Ao pid=,ppid=,command=`) {
    next unless /^\s*(\d+)\s+(\d+)\s+(.*?)\s*$/;
    ($parent{$1}, $command{$1}) = ($2, $3);
  }
  for my $pid (sort { $a <=> $b } keys %command) {
    next unless $command{$pid} =~ m{(?:^|/)\Q$option{"host-executable"}\E(?:\s|$)};
    my $parent_command = $command{$parent{$pid}} // "";
    return $pid if index($parent_command, $option{udid}) >= 0;
  }
  return undef;
}

# The process's phys_footprint in bytes, or undef when it can't be read.
sub footprint {
  my ($pid) = @_;
  my ($bytes) = `/usr/bin/footprint -p $pid -f bytes --noCategories 2>/dev/null` =~ /phys_footprint:\s*(\d+) B/;
  return $bytes;
}

sub megabytes {
  my ($bytes) = @_;
  return defined($bytes) ? sprintf("%.0f MB", $bytes / 1_048_576) : "unknown";
}

# The command writes through a pipe this process reads, so it sees each line as it comes.
my $pid = open(my $output, "-|") // die "error: cannot start @command: $!\n";
if ($pid == 0) {
  open(STDERR, ">&", \*STDOUT) or die "error: cannot send the standard error to the output: $!\n";
  exec(@command) or die "error: cannot run @command: $!\n";
}
$| = 1;

sub stop_command {
  kill("TERM", $pid);
  for (1 .. 10) { return if waitpid($pid, WNOHANG) == $pid; sleep 1; }
  kill("KILL", $pid);
  waitpid($pid, 0);
}

my $select = IO::Select->new($output);
my ($ended, $line, $last_test) = (undef, "", "none");
my $last_output = time;
my $next_measure = time + $option{"footprint-interval"};
while (1) {
  my $now = time;
  if (defined($ended) && $now >= $ended + $option{grace}) {
    print STDERR "warning: xcodebuild was still running $option{grace}s after the tests ended; stopping it\n";
    stop_command();
    exit(0);
  }
  my $reason;
  my $host = undef;
  my $bytes = undef;
  if ($now - $last_output >= $option{silence}) {
    $reason = "the test run printed nothing for $option{silence}s";
  } elsif ($now >= $next_measure) {
    $next_measure = $now + $option{"footprint-interval"};
    $host = host_pid();
    $bytes = defined($host) ? footprint($host) : undef;
    if (defined($bytes) && $bytes > $option{"footprint-limit"}) {
      $reason = "the test host's footprint passed " . megabytes($option{"footprint-limit"});
    }
  }
  if (defined($reason)) {
    $host //= host_pid();
    $bytes //= defined($host) ? footprint($host) : undef;
    print STDERR "error: $reason; stopping the run\n";
    print STDERR "error: the last test started: $last_test\n";
    print STDERR "error: the test host's footprint: " . megabytes($bytes) . "\n";
    kill("KILL", $host) if defined($host);
    stop_command();
    exit(124);
  }
  my @waits = ($last_output + $option{silence} - $now, $next_measure - $now);
  push(@waits, $ended + $option{grace} - $now) if defined($ended);
  my ($timeout) = sort { $a <=> $b } @waits;
  next unless $select->can_read($timeout > 0 ? $timeout : 0);
  my $read = sysread($output, my $chunk, 65536);
  last unless $read;
  $last_output = time;
  print $chunk;
  $line .= $chunk;
  for (split(/\n/, $line, -1)) {
    $ended //= time if /Test run with \d+ tests?\b.* (?:passed|failed) after [\d.]+ seconds/;
    if (/\bTest\b.* started\.?\s*$/) {
      ($last_test = $_) =~ s/^\W*//;
    }
  }
  $line = substr($line, rindex($line, "\n") + 1);
}
close($output);
exit($? & 127 ? 128 + ($? & 127) : $? >> 8);

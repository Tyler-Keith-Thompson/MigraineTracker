#!/bin/bash
# Runs an iOS, watchOS, tvOS or visionOS test bundle in the simulator
# (tools/apple_simulator/test_runner.bzl): inside its host app when the test names a `test_host`
# (every iOS simulator test, and HOSTED_SIMULATOR_TESTS in scripts/modules.py), else with the
# simulator's xctest agent as its host, both through xcodebuild. The placeholders are filled twice: the simulator's by the runner rule,
# the rest by the ios_unit_test, watchos_unit_test, tvos_unit_test or visionos_unit_test.
set -euo pipefail

device_type="%(device_type)s"
os_version="%(os_version)s"
platform="%(platform)s"
platform_name="%(platform_name)s"
runtime_prefix="%(runtime_prefix)s"
simulator_directory="%(simulator_directory)s"
test_bundle_path="%(test_bundle_path)s"
test_host_path="%(test_host_path)s"
test_env="%(test_env)s"
test_env_inherit=%(test_env_inherit)s
test_filter="%(test_filter)s"

work="$(mktemp -d "${TEST_TMPDIR:-${TMPDIR:-/tmp}}/${platform}_test.XXXXXX")"
# Exiting 0 takes reaching the script's last line, which sets `finished`. macOS's bash 3.2 runs an
# EXIT trap after a syntax error or an unset variable with `$?` at 0, and would exit 0 with it: a
# passing test that ran nothing.
finished=""
clean_up() {
  local status=$?
  rm -rf "$work"
  if [[ "$status" -eq 0 && -z "$finished" ]]; then
    echo "error: the test runner stopped before its end" >&2
    status=1
  fi
  exit "$status"
}
trap clean_up EXIT

# Copies a bundle Bazel built (a directory, or a zip of one; an app's sits under Payload/) into the
# work directory and prints its path. Writable: Bazel's outputs are read-only, and the agent and
# xcodebuild write beside the bundle.
unpack() {
  local path="$1" extension="$2"
  local into="$work/unpacked-$extension"
  mkdir "$into"
  if [[ "$path" == *."$extension" ]]; then
    cp -cRL "$path" "$into"
  else
    unzip -qq -d "$into" "$path"
  fi
  local bundle
  bundle="$(find "$into" -maxdepth 2 -name "*.$extension" -type d -print -quit)"
  mv "$bundle" "$work"
  bundle="$work/$(basename "$bundle")"
  chmod -R u+w "$bundle"
  echo "$bundle"
}
bundle="$(unpack "$test_bundle_path" xctest)"
bundle_name="$(basename "$bundle" .xctest)"
host=""
host_bundle_id=""
if [[ -n "$test_host_path" ]]; then
  host="$(unpack "$test_host_path" app)"
  host_bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$host/Info.plist")"
fi

runtime="com.apple.CoreSimulator.SimRuntime.${runtime_prefix}-${os_version//./-}"
if ! xcrun simctl list runtimes | grep -qF "$runtime"; then
  echo "error: the $platform_name $os_version simulator runtime, which Xcode's $platform_name SDK needs, isn't installed." >&2
  echo "Install it with \`xcodebuild -downloadPlatform $platform_name\`, or in Xcode's Settings > Components." >&2
  exit 1
fi

# One simulator per device type and version, made the first time and kept, so later runs only boot
# it. Named after both, so a new Xcode makes a new one rather than reusing the old. Every Bazel
# server on the Mac (each worktree's, a mutation run's copy) shares it: it is never shut down here,
# as another server's test may be running in it, and finding, creating and booting it happen under
# one lock, so two servers don't make two of the same name or boot it twice.
name="bazel-${platform}-test-${device_type//[^A-Za-z0-9]/-}-${os_version}"
lock="/tmp/${name}.lock"
/usr/bin/perl -MFcntl=:flock -e '
  my ($lock, $name, $device_type, $runtime, $platform_name, $os_version, $out) = @ARGV;
  open(my $handle, ">>", $lock) or die "error: cannot open the simulator lock $lock: $!\n";
  flock($handle, LOCK_EX) or die "error: cannot lock $lock: $!\n";
  my ($udid) = `xcrun simctl list devices "$platform_name $os_version"` =~ /^\s+\Q$name\E \(([0-9A-F-]{36})\)/m;
  if (!$udid) {
    chomp($udid = `xcrun simctl create "$name" "$device_type" "$runtime"`);
    die "error: xcrun simctl create \"$name\" \"$device_type\" $runtime failed\n" if $? or !$udid;
  }
  system("xcrun simctl bootstatus $udid -b >/dev/null") == 0
    or die "error: the simulator $name ($udid) did not boot\n";
  open(my $result, ">", $out) or die "error: cannot write $out: $!\n";
  print $result $udid;
' "$lock" "$name" "$device_type" "$runtime" "$platform_name" "$os_version" "$work/udid"
udid="$(cat "$work/udid")"

# The test's environment: the test rule's `env` and the variables `env_inherit` names that are set.
# But for PRODUCT_MODULE_NAME, which is the runner's: the Swift module the bundle's tests are in,
# which Xcode matches a filter's Swift Testing suites against (the bundle's name, the default,
# matches none). scripts/modules.py's generated tests set it.
environment=()
module="$bundle_name"
if [[ -n "$test_env" ]]; then
  IFS=',' read -r -a pairs <<<"$test_env"
  for pair in "${pairs[@]}"; do
    if [[ "$pair" == PRODUCT_MODULE_NAME=* ]]; then
      module="${pair#*=}"
    else
      environment+=("$pair")
    fi
  done
fi
for variable in "${test_env_inherit[@]:-}"; do
  if [[ -n "$variable" && -n "${!variable+set}" ]]; then
    environment+=("$variable=${!variable}")
  fi
done
# Bazel's own, as rules_apple's iOS runner passes them: a test writes what it leaves for the
# developer (a failed snapshot) to TEST_UNDECLARED_OUTPUTS_DIR.
for variable in TEST_UNDECLARED_OUTPUTS_DIR TEST_SRCDIR TEST_PREMATURE_EXIT_FILE XML_OUTPUT_FILE; do
  if [[ -n "${!variable:-}" ]]; then
    environment+=("$variable=${!variable}")
  fi
done
# XCTest turns each runtime issue the host logs into an XCTIssue, symbolicating its backtrace and
# sending it to xcodebuild, and keeps them all. ViewInspector reads views outside SwiftUI's graph, so
# every scaled metric it passes logs "Accessing Environment<...>'s value outside of being installed on
# a View": HomeFeatureTests logged about 80,000 (up to 2,400 a second), its host's footprint climbed
# from 70 MB to over 500 MB and its CPU to 230% on a 20-core Mac, and on CI's 3-core runner the host
# never ended. No test reads them; Swift Testing's own issues still fail a test.
environment+=("XCTDisableRuntimeIssues=YES")

# `--test_filter` (TESTBRIDGE_TEST_ONLY) and the test rule's `test_filter`: a comma-separated list of
# `Suite`, `Suite/test()` or an XCTest `Class/test`, each optionally after `<Module>.`; in a hosted
# run, a `-` before an entry skips it.
filters=()
for list in "${TESTBRIDGE_TEST_ONLY:-}" "$test_filter"; do
  if [[ -n "$list" ]]; then
    IFS=',' read -r -a entries <<<"$list"
    filters+=("${entries[@]}")
  fi
done

developer="${DEVELOPER_DIR:-$(xcode-select -p)}/Platforms/$simulator_directory.platform/Developer"
log="$work/test.log"
status=0
# xcodebuild runs the tests, from an xctestrun file. Hosted, it installs the host, launches it with
# the bundle injected (libXCTestBundleInject), and runs the tests inside it, where UIKit has an
# application and scenes. Hostless, the simulator's xctest agent is the test host, as Xcode runs a
# bundle with none. Either way it writes a result bundle, which names each test as a filter does
# (`Suite/test()`, where the log has display names): scripts/mutate.py reads the tests that caught a
# mutant from it. The xctestrun file carries the environment and the filter: Xcode filters Swift
# Testing's tests only through its OnlyTestingIdentifiers and SkipTestingIdentifiers, with each
# entry's functions grouped under its suite.
host_name=""
if [[ -n "$host" ]]; then
  host_name="$(basename "$host" .app)"
fi
/usr/bin/perl -e '
  my ($out, $bundle_name, $module, $host_name, $simulator_directory, $developer, $filters, @environment) = @ARGV;
  sub escape { my $s = shift; $s =~ s/&/&amp;/g; $s =~ s/</&lt;/g; $s =~ s/>/&gt;/g; return $s }
  my $variables = "";
  for my $pair (@environment) {
    my ($key, $value) = split(/=/, $pair, 2);
    $variables .= "<key>" . escape($key) . "</key><string>" . escape($value) . "</string>";
  }
  # Suite name => [functions], in the order first named; an empty list selects the whole suite.
  my (%only, @only_order, %skip, @skip_order);
  for my $entry (split(/,/, $filters)) {
    my $skipping = $entry =~ s/^-//;
    # Xcode names a test <Suite>/<test>, with no module.
    $entry =~ s/^[^\/]*?\.// if $entry =~ m{^[^/]*\.};
    next if $entry eq "";
    my ($suite, $function) = split(m{/}, $entry, 2);
    my ($table, $order) = $skipping ? (\%skip, \@skip_order) : (\%only, \@only_order);
    push(@$order, $suite) unless exists $table->{$suite};
    $table->{$suite} //= [];
    push(@{$table->{$suite}}, $function) if defined $function;
  }
  sub identifiers {
    my ($key, $table, $order) = @_;
    return "" unless @$order;
    my ($suites, $classes) = ("", "");
    for my $suite (@$order) {
      my @functions = map { "<string>" . escape($_) . "</string>" } @{$table->{$suite}};
      my $name = "<key>name</key><string>" . escape($suite) . "</string>";
      $suites .= "<dict>$name" . (@functions ? "<key>testFunctions</key><array>@functions</array>" : "") . "</dict>";
      $classes .= "<dict>$name" . (@functions ? "<key>xctestMethods</key><array>@functions</array>" : "") . "</dict>";
    }
    # A Swift Testing suite and an XCTest class per entry: the one that does not match the
    # test framework selects nothing.
    return "<key>$key</key><dict><key>suites</key><array>$suites</array><key>xctestClasses</key><array>$classes</array></dict>";
  }
  my $selection = identifiers("OnlyTestingIdentifiers", \%only, \@only_order)
    . identifiers("SkipTestingIdentifiers", \%skip, \@skip_order);
  # Hostless, the agent is the host, finding the test frameworks through the fallback path.
  my $host = "<key>TestHostPath</key><string>__PLATFORMS__/$simulator_directory.platform/Developer/Library/Xcode/Agents/xctest</string>"
    . "<key>IsAppHostedTestBundle</key><false/>";
  my $loading = "<key>DYLD_LIBRARY_PATH</key><string>__PLATFORMS__/$simulator_directory.platform/Developer/usr/lib</string>"
    . "<key>DYLD_FALLBACK_FRAMEWORK_PATH</key><string>" . escape("$developer/Library/Frameworks") . "</string>";
  if ($host_name ne "") {
    my $inject = escape("__TESTHOST__/$host_name.app/$host_name");
    $host = "<key>TestHostPath</key><string>__TESTROOT__/$host_name.app</string>"
      . "<key>IsAppHostedTestBundle</key><true/>";
    $loading = "<key>DYLD_INSERT_LIBRARIES</key><string>__PLATFORMS__/$simulator_directory.platform/Developer/usr/lib/libXCTestBundleInject.dylib</string>"
      . "<key>DYLD_LIBRARY_PATH</key><string>__PLATFORMS__/$simulator_directory.platform/Developer/usr/lib</string>"
      . "<key>DYLD_FRAMEWORK_PATH</key><string>" . escape("$developer/Library/Frameworks") . "</string>"
      . "<key>XCInjectBundleInto</key><string>$inject</string>";
  }
  open(my $file, ">", $out) or die "error: cannot write $out: $!\n";
  print $file <<"EOF";
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
<key>$bundle_name</key>
<dict>
  <key>ProductModuleName</key><string>$module</string>
  <key>TestBundlePath</key><string>__TESTROOT__/$bundle_name.xctest</string>
  $host
  <key>TestingEnvironmentVariables</key>
  <dict>
    $loading
    $variables
  </dict>
  $selection
</dict>
<key>__xctestrun_metadata__</key>
<dict><key>FormatVersion</key><integer>1</integer></dict>
</dict>
</plist>
EOF
' "$work/tests.xctestrun" "$bundle_name" "$module" "$host_name" "$simulator_directory" "$developer" \
  "$(IFS=','; echo "${filters[*]+"${filters[*]}"}")" "${environment[@]+"${environment[@]}"}"
# No simulator diagnostics: when xcodebuild decides something went wrong, even in a run whose tests
# all passed, it runs `simctl diagnose` after the tests (the device's log archive, launchd and
# CoreSimulator state, about 26 MB), which took two minutes on the CI runner and nearly doubled the
# first simulator test's time. The test log and the result bundle still hold what a failure needs.
arguments=(-xctestrun "$work/tests.xctestrun" -destination "id=$udid" -derivedDataPath "$work/derived_data"
  -collect-test-diagnostics never)
# The result bundle goes with the test's outputs, zipped after the run, for Xcode to open after a
# failure.
if [[ -n "${TEST_UNDECLARED_OUTPUTS_DIR:-}" ]]; then
  rm -rf "$TEST_UNDECLARED_OUTPUTS_DIR/$bundle_name.xcresult" "$TEST_UNDECLARED_OUTPUTS_DIR/$bundle_name.xcresult.zip"
  arguments+=(-resultBundlePath "$TEST_UNDECLARED_OUTPUTS_DIR/$bundle_name.xcresult")
fi
# One run per simulator at a time, held for the whole run: a hosted one installs and launches its
# host, and two Bazel servers' runs would reinstall the same host under each other; hostless ones
# take the same turns rather than share the simulator between two xcodebuild test sessions.
# A hosted run first uninstalls the host, under the same lock, so no other run is using it.
# xcodebuild installs over an earlier install, which keeps any file whose size and modification time
# match. Bazel gives every file the same time, and a small change to the host rarely changes its
# page-aligned binary's size, so the tests would run inside an earlier build of it, or another
# checkout's with the same bundle identifier. Uninstalling a host that isn't installed succeeds.
# The wait leaves a minute of the test's timeout for the run to say so, rather than be killed
# silently.
# xcodebuild sometimes never exits once the tests have ended: CI's HistoryFeatureTests (run
# 51522570574) printed Swift Testing's last line at 06:43:06 and sat silent until its timeout killed
# it at 06:53:09, and SettingsFeatureTests did the same on a Mac after its tests passed in 99 s. So
# once that line, "Test run with N tests ... passed|failed after", is out, xcodebuild has `grace`
# seconds to exit before it is stopped, and the log decides the result, as it does below anyway.
# It never exits on its own once that line is out, so the grace is what every target pays.
wait=$(( ${TEST_TIMEOUT:-300} > 120 ? ${TEST_TIMEOUT:-300} - 60 : ${TEST_TIMEOUT:-300} / 2 ))
grace=15
# pipefail: xcodebuild's status, not tee's.
/usr/bin/perl -MFcntl=:flock -MIO::Select -MPOSIX=WNOHANG -e '
  my ($lock, $wait, $grace, $udid, $host_bundle_id, @command) = @ARGV;
  open(my $handle, ">>", $lock) or die "error: cannot open the simulator lock $lock: $!\n";
  my $deadline = time + $wait;
  until (flock($handle, LOCK_EX | LOCK_NB)) {
    die "error: waited ${wait}s for $lock: another run holds the simulator\n" if time >= $deadline;
    sleep 1;
  }
  if ($host_bundle_id ne "") {
    system("xcrun", "simctl", "uninstall", $udid, $host_bundle_id) == 0
      or die "error: could not uninstall the earlier test host $host_bundle_id from the simulator $udid\n";
  }
  # The command writes through a pipe this process reads, so it sees each line as it comes.
  my $pid = open(my $output, "-|") // die "error: cannot start @command: $!\n";
  if ($pid == 0) {
    open(STDERR, ">&", \*STDOUT) or die "error: cannot send the standard error to the output: $!\n";
    exec(@command) or die "error: cannot run @command: $!\n";
  }
  $| = 1;
  my $select = IO::Select->new($output);
  my ($ended, $line) = (undef, "");
  while (1) {
    my $timeout = defined($ended) ? $ended + $grace - time : undef;
    if (defined($timeout) && $timeout <= 0) {
      print STDERR "warning: xcodebuild was still running ${grace}s after the tests ended; stopping it\n";
      kill("TERM", $pid);
      for (1 .. 10) { last if waitpid($pid, WNOHANG) == $pid; sleep 1; }
      kill("KILL", $pid);
      waitpid($pid, 0);
      exit(0);
    }
    next unless $select->can_read($timeout);
    my $read = sysread($output, my $chunk, 65536);
    last unless $read;
    print $chunk;
    $line .= $chunk;
    for (split(/\n/, $line, -1)) {
      $ended //= time if /Test run with \d+ tests?\b.* (?:passed|failed) after [\d.]+ seconds/;
    }
    $line = substr($line, rindex($line, "\n") + 1);
  }
  close($output);
  exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
' "/tmp/${name}.run.lock" "$wait" "$grace" "$udid" "$host_bundle_id" xcodebuild test-without-building "${arguments[@]}" 2>&1 | tee "$log" || status=$?
# One archive in place of the bundle's thousands of files: after the test exits, Bazel's
# test-setup.sh runs `stat` and `file` once per undeclared output, which for a large bundle takes
# longer than the test's timeout. tools/archive_result_bundle.sh does the same for the macOS
# bundles; these few lines repeat it rather than carry its runfiles into every runner.
result_bundle="${TEST_UNDECLARED_OUTPUTS_DIR:-}/$bundle_name.xcresult"
if [[ -n "${TEST_UNDECLARED_OUTPUTS_DIR:-}" && -d "$result_bundle" ]]; then
  rm -f "$result_bundle.zip"
  if /usr/bin/ditto -c -k --keepParent "$result_bundle" "$result_bundle.zip"; then
    rm -rf "$result_bundle"
  else
    echo "warning: could not archive $result_bundle; leaving it as a directory" >&2
  fi
fi
if [[ "$status" -ne 0 ]]; then
  echo "error: the tests exited with $status" >&2
  exit "$status"
fi

# xcodebuild can exit 0 though a test failed, when Swift Testing's failures don't reach its status.
# So the log decides, after the status.
if grep -qE 'Test run with [0-9]+ tests?.* failed|Executed [0-9]+ tests?, with [1-9][0-9]* failures?' "$log"; then
  echo "error: tests failed" >&2
  exit 1
fi
# A bundle that ran nothing can pass, as can a crash after the last test finished.
if ! grep -qE 'Test run with [1-9][0-9]* tests?|Executed [1-9][0-9]* tests?' "$log"; then
  echo "error: no tests ran; is the bundle empty, or every test left out?" >&2
  exit 1
fi
if grep -qE '(^|: )Fatal error:|^libc\+\+abi(\.dylib)?: terminating' "$log"; then
  echo "error: the log holds a crash after the tests reported" >&2
  exit 1
fi
finished=true

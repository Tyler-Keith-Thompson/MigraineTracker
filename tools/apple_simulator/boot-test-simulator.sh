#!/bin/bash
# Boots the simulator the simulator tests run in, ahead of them: the one test_runner.template.sh
# finds or makes for a platform, device type and version, under the same name and the same lock.
# A device's first boot migrates its data, which takes minutes on a CI runner; left to the first
# test, it spends that test's whole Bazel timeout, and the next one's boot hangs behind it. Booting
# any other device pays nothing for the tests, as each device migrates on its own first boot.
#
# Usage: boot-test-simulator.sh <ios|watchos> <device type> <version>
# The device type and version are the runner's: --ios_simulator_device and --ios_simulator_version
# (.bazelrc) for iOS, tools/watchos:runner's device_type and Xcode's watchOS SDK for watchOS.
# Keep the name, the lock and the steps in step with test_runner.template.sh.
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "usage: $0 <ios|watchos> <device type> <version>" >&2
  exit 2
fi
platform="$1" device_type="$2" os_version="$3"
case "$platform" in
  ios) platform_name=iOS runtime_prefix=iOS ;;
  watchos) platform_name=watchOS runtime_prefix=watchOS ;;
  *) echo "error: no simulator platform $platform (ios or watchos)" >&2; exit 2 ;;
esac

runtime="com.apple.CoreSimulator.SimRuntime.${runtime_prefix}-${os_version//./-}"
if ! xcrun simctl list runtimes | grep -qF "$runtime"; then
  echo "error: the $platform_name $os_version simulator runtime isn't installed." >&2
  exit 1
fi

name="bazel-${platform}-test-${device_type//[^A-Za-z0-9]/-}-${os_version}"
lock="/tmp/${name}.lock"
/usr/bin/perl -MFcntl=:flock -e '
  my ($lock, $name, $device_type, $runtime, $platform_name, $os_version) = @ARGV;
  open(my $handle, ">>", $lock) or die "error: cannot open the simulator lock $lock: $!\n";
  flock($handle, LOCK_EX) or die "error: cannot lock $lock: $!\n";
  my ($udid) = `xcrun simctl list devices "$platform_name $os_version"` =~ /^\s+\Q$name\E \(([0-9A-F-]{36})\)/m;
  if (!$udid) {
    chomp($udid = `xcrun simctl create "$name" "$device_type" "$runtime"`);
    die "error: xcrun simctl create \"$name\" \"$device_type\" $runtime failed\n" if $? or !$udid;
  }
  print "$name ($udid)\n";
  system("xcrun simctl bootstatus $udid -b") == 0
    or die "error: the simulator $name ($udid) did not boot\n";
' "$lock" "$name" "$device_type" "$runtime" "$platform_name" "$os_version"

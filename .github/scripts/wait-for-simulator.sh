#!/usr/bin/env bash
# Scheme TestAction pre-action (CI only): block until the simulator is booted, then write a
# UTC timestamp to the readiness marker. The CI step fails if the marker is missing.
# Inputs (environment): PATHSTAT_CI_TEST_BOOT_UDID, PATHSTAT_CI_TEST_BOOT_READY.
set -euo pipefail

udid=${PATHSTAT_CI_TEST_BOOT_UDID:?}
ready=${PATHSTAT_CI_TEST_BOOT_READY:?}

# Start the boot here if the concurrent launch did not start it. Keep the five-minute wait.
/usr/bin/perl -e 'alarm shift; exec @ARGV' 300 /usr/bin/xcrun simctl bootstatus "$udid" -b \
  > "${ready%/*}/wait.log" 2>&1
date -u +%Y-%m-%dT%H:%M:%SZ > "$ready"

#!/usr/bin/env bash
# Run on the board while a separate, unprivileged RKLLM client exercises the NPU.
set -euo pipefail

control=/proc/dynamic_debug/control
message='RKNPU: switch iommu domain from'
flags=$(awk -v message="$message" '
  $2 ~ /]rknpu_iommu_switch_domain$/ && index($0, message) { print $3 }
' "$control")
if [[ -z $flags || $flags == *$'\n'* ]]; then
  echo 'Expected exactly one RKNPU domain switch debug site.' >&2
  exit 1
fi

set_trace() {
  printf 'func rknpu_iommu_switch_domain format "%s" %s\n' "$message" "$1" > "$control"
}

# Preserve any tracing that was already active.
if [[ $flags != *p* ]]; then
  trap 'set_trace -p' EXIT
  set_trace +p
fi

start=$(date '+%Y-%m-%d %H:%M:%S.%6N')
echo 'Run the RKLLM request in another terminal, then press Enter within 120 seconds.'
if ! read -r -t 120; then
  echo 'Trace cancelled or timed out.' >&2
  exit 1
fi

# Check only this request, leaving the kernel log intact.
dmesg --kernel --color=never --since "$start" | awk '
  /RKNPU: (invalid iommu domain|failed to switch iommu domain|switch iommu domain time out)/ {
    print > "/dev/stderr"
    failed = 1
  }
  /RKNPU: switch iommu domain from [0-9]+ to [0-9]+$/ {
    if (count && $(NF-2) != previous) {
      print "Expected source domain " previous ": " $0 > "/dev/stderr"
      failed = 1
    }
    previous = $NF
    count++
  }
  END {
    if (count < 2) {
      print "Need at least two domain switches to check continuity." > "/dev/stderr"
      exit 1
    }
    if (failed) exit 1
    print count " consecutive switches; last domain: " previous
  }
'

#!/usr/bin/env bash
# cspell:words fdtget phandle iommu

set -euo pipefail

dtb=${1:?Usage: check-dtb.sh BOARD.dtb}

# Read the binary properties directly: dtc can emit labels before node names.
compatible=$(fdtget -t s "$dtb" / compatible)

if [[ " $compatible " != *" rockchip,rk3588-orangepi-5-plus "* ]]; then
  echo "Unexpected board: $compatible" >&2
  exit 1
fi

check_status() {
  local node=$1 expected=$2 actual

  actual=$(fdtget -t s "$dtb" "$node" status)

  if [[ $actual != "$expected" ]]; then
    echo "$node: expected $expected, got $actual" >&2
    exit 1
  fi
}

check_status /gpu@fb000000 disabled
check_status /gpu-panthor@fb000000 okay
check_status /npu@fdab0000 okay
check_status /iommu@fdab9000 okay

regulator=$(fdtget -t s "$dtb" /__symbols__ vdd_gpu_s0)
phandle=$(fdtget -t x "$dtb" "$regulator" phandle)
supply=$(fdtget -t x "$dtb" /gpu-panthor@fb000000 mali-supply)

if [[ -z $phandle || $supply != "$phandle" ]]; then
  echo 'Panthor mali-supply must reference vdd_gpu_s0' >&2
  exit 1
fi

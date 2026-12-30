#!/usr/bin/env bash
# Exercise warning comparisons without a kernel build or a specific compiler version.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp"/{scripts,warnings,bin}
cp scripts/warnings.sh "$tmp/scripts/"
cd "$tmp"

printf '#!/bin/sh\necho 23.1.8\n' > bin/clang
chmod +x bin/clang
export PATH="$tmp/bin:$PATH" KERNEL_COMPILER=clang

# A smaller total can still contain a new diagnostic in an existing category.
cat > warnings/6.12-clang-23.txt <<'EOF'
board.dts: Warning (alias_paths): /aliases: invalid name
net.c: warning: old [-Warray-bounds]
net.c: warning: removed [-Warray-bounds]
net.c: warning: vanished [-Warray-bounds]
EOF

cat > build.log <<'EOF'
  CC net.o
net.c:42:1: warning: old [-Warray-bounds]
board.dts:12.2-14.3: Warning (alias_paths): /aliases: invalid name
EOF
printf 'net.c:17:3:\033[m\033[K \033[35m\033[Kwarning:\033[0m new [-Warray-bounds]\n' >> build.log
bash scripts/warnings.sh 6.12 build.log report > summary

grep -Fq '::warning::3 warnings, 1 new' summary
grep -Fq '2 -Warray-bounds net.c' report
grep -Fq 'net.c:17:3: warning: new' report
grep -A1 '^New warnings$' report | grep -Fx 'net.c: warning: new [-Warray-bounds]' > /dev/null

# Preserve duplicates but ignore changes in source coordinates and diagnostic order.
sed -n '/^Normalized diagnostics$/,$p' report | tail -n +2 > warnings/6.12-clang-23.txt
sed -i 's/42:1/51:5/' build.log
bash scripts/warnings.sh 6.12 build.log report > summary
grep -Fq '3 warnings, 0 new' summary

echo 'net.c:91:2: warning: old [-Warray-bounds]' >> build.log
bash scripts/warnings.sh 6.12 build.log report > summary
grep -Fq '4 warnings, 1 new' summary

# A different series, compiler or major version requires its own baseline.
bash scripts/warnings.sh 6.1 build.log report > summary
grep -Fq 'no baseline for 6.1 clang' summary

ln -s clang bin/gcc
KERNEL_COMPILER=gcc bash scripts/warnings.sh 6.12 build.log report > summary
grep -Fq 'no baseline for 6.12 gcc' summary

printf '#!/bin/sh\necho 24.0.1\n' > bin/clang
bash scripts/warnings.sh 6.12 build.log report > summary
grep -Fq 'no baseline for 6.12 clang 24.0.1' summary

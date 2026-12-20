#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/tests.XXXXXX)
trap 'rm -rf "$work"' EXIT
for test in chatTests direct; do
    swiftc G2Link/Assistant.swift G2Link/Chats.swift "tests/$test.swift" -o "$work/$test"
    "$work/$test"
done
cp tests/reader.swift "$work/main.swift"
swiftc G2Link/Assistant.swift G2Link/Chats.swift "$work/main.swift" -o "$work/reader"
"$work/reader"

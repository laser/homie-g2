#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/tests.XXXXXX)
trap 'rm -rf "$work"' EXIT
for test in chatTests direct landmarkTests; do
    swiftc HomieG2/Assistant.swift HomieG2/Chats.swift HomieG2/Landmarks.swift "tests/$test.swift" -o "$work/$test"
    "$work/$test"
done
swiftc HomieG2/Controls.swift tests/controlTests.swift -o "$work/controls"
"$work/controls"
cp tests/reader.swift "$work/main.swift"
swiftc HomieG2/Assistant.swift HomieG2/Chats.swift HomieG2/Landmarks.swift "$work/main.swift" -o "$work/reader"
"$work/reader"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
build_directory="$(swift build --show-bin-path)"
app_sources=()
for source in Sources/MaroApp/*.swift; do
    if [[ "$source" != "Sources/MaroApp/MaroApp.swift" ]]; then app_sources+=("$source"); fi
done
# SwiftPM's native and swift-build backends lay out module and object files differently.
if [[ -d "$build_directory/Modules" ]]; then
    modules="$build_directory/Modules"; objects=("$build_directory"/MaroCore.build/*.o)
else
    modules="$build_directory"; objects=("$build_directory/MaroCore.o")
fi
swiftc -parse-as-library -g -I "$modules" \
    "${app_sources[@]}" scripts/check-redesign-ui.swift \
    "${objects[@]}" -o "$build_directory/check-redesign-ui"
echo "$build_directory/check-redesign-ui"

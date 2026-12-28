#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
flags=(-swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path "$PWD/build/ModuleCache")
suite="${1:-all}"
case "$suite" in
    engine|input|appkit|install|all) ;;
    *) echo "Use ./test.sh [engine|input|appkit|install|all]" >&2; exit 2 ;;
esac
if [[ "$suite" == all || "$suite" == engine ]]; then
    xcrun swiftc "${flags[@]}" Sources/ScrollEngine.swift Tests/EngineTests.swift -o build/EngineTests
    build/EngineTests
fi
if [[ "$suite" == all || "$suite" == input ]]; then
    xcrun swiftc "${flags[@]}" Sources/Input.swift Sources/ScrollEvent.swift Tests/InputTests.swift -o build/InputTests
    build/InputTests
fi
if [[ "$suite" == all || "$suite" == appkit ]]; then
    xcrun swiftc "${flags[@]}" Sources/{MainMenu,ScrollEngine,ScrollEvent}.swift Tests/AppKitTests.swift -o build/AppKitTests
    build/AppKitTests
fi
if [[ "$suite" == all || "$suite" == install ]]; then
    xcrun swiftc "${flags[@]}" Sources/{Input,Installation,Marker,Runtime,ScrollEngine,ScrollEvent}.swift \
        Tests/InstallTests.swift -o build/InstallTests
    build/InstallTests
fi

#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$ROOT/build/tests"
xcrun swiftc -parse-as-library -module-cache-path "$ROOT/build/tests/module-cache" "$ROOT/Sources/Core.swift" "$ROOT/Sources/Ubuntu.swift" "$ROOT/tests/CoreTests.swift" -o "$ROOT/build/tests/core-tests"
python3 - "$ROOT/build/tests/core-tests" <<'RUNTEST'
import subprocess,sys
subprocess.run([sys.argv[1]],check=True,timeout=60)
RUNTEST
for script in "$ROOT"/scripts/*.sh; do bash -n "$script"; done
xcrun swiftc -parse-as-library -module-cache-path "$ROOT/build/tests/module-cache" "$ROOT/Sources/Core.swift" "$ROOT/Sources/Ubuntu.swift" "$ROOT/Sources/Services.swift" "$ROOT/Sources/Model.swift" "$ROOT/tests/ModelTests.swift" -o "$ROOT/build/tests/model-tests"
python3 - "$ROOT/build/tests/model-tests" <<'RUNTEST'
import subprocess,sys
subprocess.run([sys.argv[1]],check=True,timeout=60)
RUNTEST

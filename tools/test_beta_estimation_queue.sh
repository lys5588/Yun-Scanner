#!/bin/bash
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Copyright 2026. See LICENSE and NOTICE.
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$root/.build/queue-tests"
python3 - "$root" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
source=(root/'arkit-3dgs-scanner/Beta/BetaEstimationQueue.swift').read_text()
(root/'.build/queue-tests/Queue.swift').write_text(source.replace('import SwiftUI','').replace('import UIKit','import Foundation'))
PY
swiftc -parse-as-library "$root/.build/queue-tests/Queue.swift" "$root/tools/test_beta_estimation_queue.swift" -o "$root/.build/queue-tests/test"
"$root/.build/queue-tests/test"

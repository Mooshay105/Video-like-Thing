#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift run "Video-like Thing" "${@:-test.mov}"

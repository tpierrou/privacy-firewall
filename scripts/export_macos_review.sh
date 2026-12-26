#!/usr/bin/env bash
# Focused source package: excludes activity, credentials, binaries, and caches.
set -euo pipefail
task_root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$task_root"
mkdir -p build/review
task_archive="build/review/macos-observation-source.tar.gz"
tar --exclude='*/.build' --exclude='*/.swiftpm' --exclude='*/Pods' \
  --exclude='*/ephemeral' --exclude='*/xcuserdata' --exclude='*/.DS_Store' \
  -czf "$task_archive" README.md analysis_options.yaml pubspec.yaml pubspec.lock \
  .gitignore assets lib macos native test integration_test scripts docs
shasum -a 256 "$task_archive"

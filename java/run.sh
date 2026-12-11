#!/usr/bin/env bash
# Compiles and runs the demo on Linux/macOS. Needs lib/*.jar and BP_DB_PASSWORD.
set -euo pipefail
: "${BP_DB_PASSWORD:?Set BP_DB_PASSWORD first}"
rm -rf out
javac -d out -cp "lib/*" $(find src -name '*.java')
java -cp "out:lib/*" com.brightpath.Demo

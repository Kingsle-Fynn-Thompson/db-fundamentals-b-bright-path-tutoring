#!/usr/bin/env bash
# Compiles and runs the JUnit tests on Linux/macOS. Needs lib/*.jar (PostgreSQL driver and
# junit-platform-console-standalone) and BP_DB_PASSWORD, and a database loaded with the seed.
set -euo pipefail
: "${BP_DB_PASSWORD:?Set BP_DB_PASSWORD first}"
rm -rf out-test
javac -d out-test -cp "lib/*" $(find src test -name '*.java')
JUNIT=$(ls lib/junit-platform-console-standalone*.jar | head -1)
PGJAR=$(ls lib/postgresql*.jar | head -1)
java -jar "$JUNIT" execute --class-path "out-test:$PGJAR" --scan-class-path out-test --disable-banner --disable-ansi-colors

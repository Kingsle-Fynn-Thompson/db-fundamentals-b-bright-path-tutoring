# Compiles and runs the JUnit tests on Windows PowerShell.
# Needs in lib\: the PostgreSQL driver jar and junit-platform-console-standalone-*.jar.
# The database must already be loaded with sql\01_schema.sql and sql\02_seed.sql.
#   $env:BP_DB_PASSWORD = "your-postgres-password"
#   .\run-tests.ps1
$ErrorActionPreference = "Stop"
if (-not $env:BP_DB_PASSWORD) { throw "Set BP_DB_PASSWORD first:  `$env:BP_DB_PASSWORD = 'your-password'" }
$junit = Get-ChildItem lib -Filter "junit-platform-console-standalone*.jar" | Select-Object -First 1
$pg    = Get-ChildItem lib -Filter "postgresql*.jar" | Select-Object -First 1
if (-not $junit) { throw "Put junit-platform-console-standalone-*.jar in the lib folder." }
if (-not $pg)    { throw "Put the PostgreSQL JDBC jar in the lib folder." }
if (Test-Path out-test) { Remove-Item out-test -Recurse -Force }
$files = Get-ChildItem -Path src, test -Recurse -Filter *.java | ForEach-Object { $_.FullName }
javac -d out-test -cp "lib/*" $files
if ($LASTEXITCODE -ne 0) { throw "Compilation failed" }
java -jar $junit.FullName execute --class-path "out-test;$($pg.FullName)" --scan-class-path out-test --disable-banner --disable-ansi-colors

# Compiles and runs the demo on Windows PowerShell.
# 1. Put the PostgreSQL JDBC jar (postgresql-42.x.x.jar) in the lib folder.
# 2. Set the password for this window only:  $env:BP_DB_PASSWORD = "your-password"
# 3. Run:  .\run.ps1
$ErrorActionPreference = "Stop"
if (-not $env:BP_DB_PASSWORD) { throw "Set BP_DB_PASSWORD first:  `$env:BP_DB_PASSWORD = 'your-password'" }
if (-not (Get-ChildItem lib -Filter *.jar -ErrorAction SilentlyContinue)) { throw "Put the PostgreSQL JDBC jar in the lib folder." }
if (Test-Path out) { Remove-Item out -Recurse -Force }
$files = Get-ChildItem -Path src -Recurse -Filter *.java | ForEach-Object { $_.FullName }
javac -d out -cp "lib/*" $files
if ($LASTEXITCODE -ne 0) { throw "Compilation failed" }
java -cp "out;lib/*" com.brightpath.Demo

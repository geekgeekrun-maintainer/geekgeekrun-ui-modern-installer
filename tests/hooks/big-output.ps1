# Contract test (T013): 1 MB to stdout and 64 KB to stderr; the runner must not block and must cap the log.
$line = 'x' * 1023
for ($i = 0; $i -lt 1024; $i++) { [Console]::Out.WriteLine($line) }
for ($i = 0; $i -lt 64; $i++) { [Console]::Error.WriteLine($line) }
exit 0

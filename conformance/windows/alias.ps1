# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

param([string]$Alias)
$dir = $PSScriptRoot
$out = Join-Path $dir "alias-$Alias.txt"
$cmd = Join-Path $dir "alias-$Alias.cmd"
Remove-Item $out -ErrorAction SilentlyContinue
$exe = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\$Alias.exe"
@"
@echo off
"$exe" --version > "$out" 2>&1
"$exe" policy >> "$out" 2>&1
echo exit %errorlevel% >> "$out"
"@ | Set-Content -Encoding ASCII $cmd
schtasks /create /f /tn slpc-alias /tr "`"$cmd`"" /sc once /st 23:59 /ru $env:USERNAME /it 2>&1 | Out-Null
schtasks /run /tn slpc-alias 2>&1 | Out-Null
for ($i = 0; $i -lt 40; $i++) {
    if ((Test-Path $out) -and (Select-String -Path $out -Pattern '^exit ' -Quiet)) { break }
    Start-Sleep -Milliseconds 500
}
schtasks /delete /f /tn slpc-alias 2>&1 | Out-Null
if (Test-Path $out) { Get-Content $out } else { "nothing" }

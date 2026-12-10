# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

param([string]$Family, [string]$App, [string]$Image)
$dir = $PSScriptRoot
$out = Join-Path $dir "probe-$Image.txt"
Remove-Item $out -ErrorAction SilentlyContinue
$before = @(Get-Process -Name $Image -ErrorAction SilentlyContinue | ForEach-Object Id)
function In-Console([string]$Name, [string]$Command) {
    schtasks /create /f /tn $Name /tr $Command /sc once /st 23:59 /ru $env:USERNAME /it 2>&1 | Out-Null
    schtasks /run /tn $Name 2>&1 | Out-Null
}
In-Console "slpc-launch" "explorer.exe shell:AppsFolder\$Family!$App"
Start-Sleep -Seconds 12
In-Console "slpc-probe" "powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $dir\probe.ps1 $Image $out"
for ($i = 0; $i -lt 30; $i++) {
    if ((Test-Path $out) -and (Select-String -Path $out -Pattern '^done$' -Quiet)) { break }
    Start-Sleep -Milliseconds 500
}
$started = @(Get-Process -Name $Image -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id })
$seen = if (Test-Path $out) { Get-Content $out } else { @() }
$window = $seen | Where-Object { $_ -match "^(\d+)`tTrue`t(.*)$" -and $started.Id -contains [int]$Matches[1] } | Select-Object -First 1
if ($window) { "window`t$(($window -split "`t")[2])" }
elseif ($started) { "no window" }
else { "not running" }
$started | Stop-Process -Force -ErrorAction SilentlyContinue
schtasks /delete /f /tn slpc-launch 2>&1 | Out-Null
schtasks /delete /f /tn slpc-probe 2>&1 | Out-Null

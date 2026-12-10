# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

param([string]$Image, [string]$Out)
Get-Process -Name $Image -ErrorAction SilentlyContinue |
    ForEach-Object { "$($_.Id)`t$($_.MainWindowHandle -ne 0)`t$($_.MainWindowTitle)" } |
    Set-Content $Out
"done" | Add-Content $Out

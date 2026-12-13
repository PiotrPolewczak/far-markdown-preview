# install.ps1 - installs the Markdown preview macro for Far Manager 3.
#   1. MarkdownPreview.lua -> %FARPROFILE%\Macros\scripts   (no admin needed)
#   2. mdpreview.hrc       -> <FarColorer>\base\auto         (needs admin when
#      Far is in Program Files; without it the preview still works, but
#      tables, lists and code blocks are not colored)
# Close Far before running.
param([string]$FarDir)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

$profileDir = if ($env:FARPROFILE) { $env:FARPROFILE } else { Join-Path $env:APPDATA 'Far Manager\Profile' }
$scripts = Join-Path $profileDir 'Macros\scripts'
New-Item -ItemType Directory -Force $scripts | Out-Null
Copy-Item (Join-Path $here 'MarkdownPreview.lua') $scripts -Force
Write-Host "Macro:  $scripts\MarkdownPreview.lua"

if (-not $FarDir) {
  $FarDir = @("$env:ProgramFiles\Far Manager", "${env:ProgramFiles(x86)}\Far Manager") |
            Where-Object { Test-Path "$_\Plugins\FarColorer" } | Select-Object -First 1
}
$auto = if ($FarDir) { Join-Path $FarDir 'Plugins\FarColorer\base\auto' }
if (-not $auto -or -not (Test-Path $auto)) {
  Write-Warning "FarColorer not found. Run again with -FarDir <Far folder>, or copy mdpreview.hrc to <Far>\Plugins\FarColorer\base\auto yourself."
  exit 1
}
try {
  Copy-Item (Join-Path $here 'mdpreview.hrc') $auto -Force
  Write-Host "Scheme: $auto\mdpreview.hrc"
} catch {
  Write-Warning "Cannot write to $auto. Run this script as administrator to install mdpreview.hrc."
  exit 1
}
Write-Host 'Done. Start Far and press Alt+F3 on a .md file.'

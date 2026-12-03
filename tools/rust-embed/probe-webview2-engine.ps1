#requires -Version 5.1
<#
.SYNOPSIS
    Runs the 206-type sweep in the V8 that Windows already has: Edge/WebView2.

.DESCRIPTION
    WebView2 is not an in-process script engine. Its public API is a browser
    controller: you need WebView2Loader.dll (shipped with the SDK, not with the
    runtime), a window, a message pump, and asynchronous ExecuteScript calls.
    This probe therefore runs the identical shim/bundle/sweep in the installed
    Edge in headless mode, which is the same Chromium/V8 build the WebView2
    runtime uses. It answers the JS-engine question (parity and speed); the
    hosting cost is documented separately in ../RUST-PORT.md.

    The output is the probe's usual `===DUMP===` … `===COUNTS===` block, ready
    to diff against node-reference.cjs.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools/rust-embed/probe-webview2-engine.ps1 `
        -Out C:\Users\me\edge-dump.txt
#>
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [string]$Edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    [string]$Out = ''
)

$ErrorActionPreference = 'Stop'

foreach ($path in @(
    (Join-Path $RepoRoot 'vendor\cstimer_module.js'),
    (Join-Path $PSScriptRoot 'shim.js'),
    (Join-Path $PSScriptRoot 'sweep.js'),
    (Join-Path $PSScriptRoot 'types.json')
)) {
    if (!(Test-Path $path)) { throw "missing probe input: $path" }
}
if (!(Test-Path $Edge)) { throw "Microsoft Edge not found at $Edge" }

# No `</script>` may appear in the inlined sources or the page would close the
# script element early. The bundle and the shim are checked by the Rust probes;
# assert it here too, because these files are assembled at run time.
$shim = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'shim.js'))
$bundle = [IO.File]::ReadAllText((Join-Path $RepoRoot 'vendor\cstimer_module.js'))
$sweep = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'sweep.js')).Replace(
    '__TYPES__', [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'types.json')))
foreach ($source in @($shim, $bundle, $sweep)) {
    if ($source.Contains('</script')) { throw 'an inlined source contains </script>' }
}

$work = Join-Path $env:TEMP ('puzzle-timer-webview2-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$page = Join-Path $work 'probe.html'
$dom = Join-Path $work 'dom.html'
$err = Join-Path $work 'edge.err'
$profile = Join-Path $work 'profile'

$html = @'
<!doctype html>
<meta charset="utf-8">
<body><pre id="out">running</pre>
<script>
__PUZZLE_TIMER_SHIM__
</script>
<script>
__PUZZLE_TIMER_BUNDLE__
</script>
<script>
var __result = __PUZZLE_TIMER_SWEEP__;
document.getElementById('out').textContent = __result;
</script>
</body>
'@
$html = $html.Replace('__PUZZLE_TIMER_SHIM__', $shim).
    Replace('__PUZZLE_TIMER_BUNDLE__', $bundle).
    Replace('__PUZZLE_TIMER_SWEEP__', $sweep)
[IO.File]::WriteAllText($page, $html, (New-Object Text.UTF8Encoding $false))

$version = (Get-Item $Edge).VersionInfo.ProductVersion
Write-Output "Edge/WebView2 engine $version"
$process = Start-Process -FilePath $Edge -Wait -PassThru -WindowStyle Hidden `
    -ArgumentList @(
        '--headless=new',
        '--disable-gpu',
        '--no-sandbox',
        "--user-data-dir=$profile",
        '--dump-dom',
        ([Uri]$page).AbsoluteUri
    ) -RedirectStandardOutput $dom -RedirectStandardError $err
if ($process.ExitCode -ne 0) {
    Write-Output (Get-Content $err -TotalCount 20)
    throw "Edge exited with $($process.ExitCode)"
}

$text = [IO.File]::ReadAllText($dom, [Text.Encoding]::UTF8)
$match = [regex]::Match($text, '(?s)<pre id="out">(.*?)</pre>')
if (!$match.Success) { throw 'the probe page did not produce a <pre id="out">' }
# The DOM is CRLF on Windows; the reference dumps are LF, so normalise.
$result = ([System.Net.WebUtility]::HtmlDecode($match.Groups[1].Value)).Replace("`r`n", "`n")

if ($Out) {
    [IO.File]::WriteAllText($Out, $result, (New-Object Text.UTF8Encoding $false))
    Write-Output "wrote $Out ($($result.Length) chars)"
} else {
    Write-Output $result
}

Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue

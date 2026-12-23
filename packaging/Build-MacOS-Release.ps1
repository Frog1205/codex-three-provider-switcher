param(
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version = '1.3.0',
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$ArtifactSuffix = 'V_1.3_260829.02',
    [string]$OutputDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'dist')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression

# Compress-Archive on Windows cannot store Unix permissions, and Windows
# PowerShell 5.1 also writes backslashes in entry names. Either one breaks
# double-clicking the .command file on macOS, so write the archive directly.
function New-MacArchive([string]$SourceRoot, [string]$RootName, [string]$Destination) {
    $root = [IO.Path]::GetFullPath($SourceRoot).TrimEnd('\', '/')
    $memory = New-Object IO.MemoryStream
    $zip = New-Object IO.Compression.ZipArchive($memory, [IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        foreach ($file in ([IO.Directory]::GetFiles($root, '*', [IO.SearchOption]::AllDirectories) | Sort-Object)) {
            $name = $RootName + '/' + $file.Substring($root.Length + 1).Replace('\', '/')
            $data = [IO.File]::ReadAllBytes($file)
            if ($file.EndsWith('.command')) {
                # A CRLF checkout would make the shebang unusable. Latin-1 keeps every other byte.
                $latin1 = [Text.Encoding]::GetEncoding(28591)
                $data = $latin1.GetBytes($latin1.GetString($data).Replace("`r`n", "`n"))
            }
            $stream = $zip.CreateEntry($name, [IO.Compression.CompressionLevel]::Optimal).Open()
            try { $stream.Write($data, 0, $data.Length) } finally { $stream.Dispose() }
        }
    }
    finally { $zip.Dispose() }

    # Mark each central directory record as made on Unix (3) and set its mode:
    # 0100755 for .command files, 0100644 for the rest.
    $bytes = $memory.ToArray()
    $end = $bytes.Length - 22
    $count = [BitConverter]::ToUInt16($bytes, $end + 10)
    $offset = [int][BitConverter]::ToUInt32($bytes, $end + 16)
    for ($i = 0; $i -lt $count; $i++) {
        if ([BitConverter]::ToUInt32($bytes, $offset) -ne 0x02014b50) { throw 'Unexpected ZIP central directory layout.' }
        $nameLength = [BitConverter]::ToUInt16($bytes, $offset + 28)
        $name = [Text.Encoding]::UTF8.GetString($bytes, $offset + 46, $nameLength)
        $mode = if ($name.EndsWith('.command')) { 0x81ED } else { 0x81A4 }
        $bytes[$offset + 5] = 3
        $bytes[$offset + 38] = 0
        $bytes[$offset + 39] = 0
        $bytes[$offset + 40] = $mode -band 0xFF
        $bytes[$offset + 41] = $mode -shr 8
        $offset += 46 + $nameLength + [BitConverter]::ToUInt16($bytes, $offset + 30) + [BitConverter]::ToUInt16($bytes, $offset + 32)
    }
    [IO.File]::WriteAllBytes($Destination, $bytes)
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$outputFullPath = [IO.Path]::GetFullPath($OutputDir)
[IO.Directory]::CreateDirectory($outputFullPath) | Out-Null
$tag = if ([string]::IsNullOrWhiteSpace($ArtifactSuffix)) { '' } else { "-$ArtifactSuffix" }
$packageName = "Codex-Three-Provider-Switcher-macOS-AppleSilicon$tag"
$archivePath = Join-Path $outputFullPath "$packageName.zip"
$stagingRoot = Join-Path $env:TEMP ('codex-switcher-macos-' + [guid]::NewGuid().ToString('N'))
$packageRoot = Join-Path $stagingRoot $packageName

try {
    [IO.Directory]::CreateDirectory((Join-Path $packageRoot 'macos')) | Out-Null
    [IO.Directory]::CreateDirectory((Join-Path $packageRoot 'src')) | Out-Null
    foreach ($file in @('TokenModelSwitch.py', 'Start-Token-Model-Switch.command', 'README.md')) {
        [IO.File]::Copy((Join-Path $repoRoot "macos\$file"), (Join-Path $packageRoot "macos\$file"), $true)
    }
    foreach ($file in @('providers.json', 'deepseek-model-catalog.json')) {
        [IO.File]::Copy((Join-Path $repoRoot "src\$file"), (Join-Path $packageRoot "src\$file"), $true)
    }
    foreach ($file in @('README.md', 'LICENSE')) {
        [IO.File]::Copy((Join-Path $repoRoot $file), (Join-Path $packageRoot $file), $true)
    }
    if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath -Force }
    New-MacArchive -SourceRoot $packageRoot -RootName $packageName -Destination $archivePath
    $hash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    [pscustomobject]@{ File = (Split-Path -Leaf $archivePath); Bytes = (Get-Item $archivePath).Length; SHA256 = $hash }
}
finally {
    if (Test-Path -LiteralPath $stagingRoot) {
        $resolvedStaging = [IO.Path]::GetFullPath($stagingRoot)
        $resolvedTemp = [IO.Path]::GetFullPath($env:TEMP)
        if (-not $resolvedStaging.StartsWith($resolvedTemp, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to remove staging directory outside TEMP: $resolvedStaging"
        }
        Remove-Item -LiteralPath $resolvedStaging -Recurse -Force
    }
}

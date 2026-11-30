<#
.SYNOPSIS
    Finds files matching a glob relative to a search directory.
.DESCRIPTION
    Supports globstar including zero directories and literal paths. Optional exclusions
    prevent discovery inside a separate helper checkout.
.PARAMETER SearchPath
    Directory to search.
.PARAMETER FilePattern
    Relative glob or literal file path.
.PARAMETER ExcludePath
    Optional directory excluded from recursive discovery.
.PARAMETER Strict
    Reject paths outside the search directory and symbolic link files.
.EXAMPLE
    ./Find-GlobFiles.ps1 -SearchPath ./src -FilePattern '**/*.ps1'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$SearchPath,
    [Parameter(Mandatory)]
    [string]$FilePattern,
    [string]$ExcludePath = '',
    [switch]$Strict
)

$root = (Resolve-Path -LiteralPath $SearchPath).Path
$patternText = $FilePattern.Replace('\', '/')
if ($Strict -and ([IO.Path]::IsPathRooted($patternText) -or $patternText -match '^[A-Za-z]:' -or $patternText -match '[\r\n]' -or
    @($patternText -split '/' | Where-Object { $_ -eq '..' }).Count -gt 0)) {
    throw "File pattern must be relative to the search directory: $FilePattern"
}
$exclude = if ($ExcludePath) { [IO.Path]::GetFullPath($ExcludePath).TrimEnd('/', '\') } else { '' }
$comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
if ($exclude -and -not $exclude.StartsWith($root.TrimEnd('/', '\') + [IO.Path]::DirectorySeparatorChar, $comparison)) {
    $exclude = ''
}
$pattern = [regex]::Replace($patternText, '\[[^\]]+\]|\*\*/|\*\*|\*|\?|.', {
    param($token)
    switch ($token.Value) {
        '**/' { '(?:.*/)?' }
        '**' { '.*' }
        '*' { '[^/]*' }
        '?' { '[^/]' }
        default {
            if ($token.Value.StartsWith('[') -and $token.Value.EndsWith(']')) {
                '[' + [regex]::Escape($token.Value.Substring(1, $token.Value.Length - 2)) + ']'
            }
            else { [regex]::Escape($token.Value) }
        }
    }
})
$hasWildcard = $patternText -match '[*?\[]'
$direct = Join-Path $root $patternText
$files = if (-not $hasWildcard -and (Test-Path -LiteralPath $direct -PathType Leaf)) {
    Get-Item -LiteralPath $direct
}
else {
    Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
        $relative = [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/')
        $matchPath = if ($patternText.Contains('/')) { $relative } else { $_.Name }
        if ($hasWildcard) { $matchPath -match "^$pattern$" }
        else { $_.Name -ieq $patternText }
    }
}
foreach ($file in $files) {
    if ($exclude -and ($file.FullName.Equals($exclude, $comparison) -or
        $file.FullName.StartsWith($exclude + [IO.Path]::DirectorySeparatorChar, $comparison))) { continue }
    if ($Strict -and ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Symbolic link files are not supported: $($file.FullName)"
    }
    $file
}

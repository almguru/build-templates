<#
.SYNOPSIS
    Discovers and validates PowerShell build sources.
.DESCRIPTION
    Lints selected sources, validates module manifests and emits Azure Pipelines
    variables containing the exact source-relative paths to stage.
.PARAMETER SourceDirectory
    Root directory for source discovery.
.PARAMETER ArtifactStagingDirectory
    Existing artifact staging root used to validate the destination.
.PARAMETER BuildSpec
    Newline-separated source glob patterns relative to SourceDirectory.
.PARAMETER TestFiles
    Pester test-file glob relative to SourceDirectory. Matching sources are still
    analyzed but excluded from staging.
.PARAMETER ArtifactName
    Output folder relative to ArtifactStagingDirectory.
.PARAMETER AnalyzerSeverity
    Comma-separated PSScriptAnalyzer severities that fail validation.
.PARAMETER TemplateFilesPath
    Template checkout excluded from discovery when nested under the source root.
.PARAMETER SarifDirectory
    Optional directory in which to create a SARIF report of analyzer findings.
.EXAMPLE
    ./scripts/Invoke-PowerShellValidation.ps1 -SourceDirectory ./src -ArtifactStagingDirectory ./artifacts
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$SourceDirectory,
    [Parameter(Mandatory)]
    [string]$ArtifactStagingDirectory,
    [AllowEmptyString()]
    [string]$BuildSpec = "**/*.ps1`n**/*.psm1`n**/*.psd1",
    [string]$ArtifactName = 'PowerShell',
    [string]$AnalyzerSeverity = 'Error,Warning',
    [string]$TemplateFilesPath = (Split-Path $PSScriptRoot -Parent),
    [string]$SarifDirectory = '',
    [string]$TestFiles = '**/*.Tests.ps1'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $SourceDirectory).Path
$comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }

function Test-Within {
    param([string]$Parent, [string]$Child)
    $parentPath = [IO.Path]::GetFullPath($Parent).TrimEnd('/', '\')
    $childPath = [IO.Path]::GetFullPath($Child).TrimEnd('/', '\')
    $childPath.Equals($parentPath, $comparison) -or
        $childPath.StartsWith($parentPath + [IO.Path]::DirectorySeparatorChar, $comparison)
}

function Assert-NoLinks {
    param([string]$Parent, [string]$Path)
    $current = $Parent
    foreach ($segment in ([IO.Path]::GetRelativePath($Parent, $Path) -split '[\\/]')) {
        $current = Join-Path $current $segment
        if ((Test-Path -LiteralPath $current) -and
            ((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Symbolic links are not supported in build paths: $current"
        }
    }
}

$sourceFiles = @(
    foreach ($mask in ($BuildSpec -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
        & "$PSScriptRoot/Find-GlobFiles.ps1" -SearchPath $root -FilePattern $mask `
            -ExcludePath $TemplateFilesPath -Strict |
            Where-Object { $_.Extension -in @('.ps1', '.psm1', '.psd1') }
    }
)
$pathComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
$seenPaths = [Collections.Generic.HashSet[string]]::new($pathComparer)
$sourceFiles = @($sourceFiles | Where-Object { $seenPaths.Add($_.FullName) })
$testPaths = [Collections.Generic.HashSet[string]]::new($pathComparer)
foreach ($file in (& "$PSScriptRoot/Find-GlobFiles.ps1" -SearchPath $root -FilePattern $TestFiles -ExcludePath $TemplateFilesPath -Strict)) {
    $null = $testPaths.Add($file.FullName)
}
if ($sourceFiles.Count -eq 0) {
    Write-Host 'No PowerShell source files found; skipping lint and staging.'
    Write-Host '##vso[task.setvariable variable=almguruPowerShellHasSource]false'
    return
}
foreach ($file in $sourceFiles) { Assert-NoLinks $root $file.FullName }

if ([string]::IsNullOrWhiteSpace($ArtifactName) -or [IO.Path]::IsPathRooted($ArtifactName) -or
    $ArtifactName -match '^[A-Za-z]:' -or $ArtifactName -match '[\r\n]' -or
    @($ArtifactName -split '[\\/]' | Where-Object { $_ -eq '..' }).Count -gt 0) {
    throw "artifactName must be a nonempty relative path without '..' segments."
}
$stagingRoot = (Resolve-Path -LiteralPath $ArtifactStagingDirectory).Path
$destination = [IO.Path]::GetFullPath((Join-Path $stagingRoot $ArtifactName))
if (-not (Test-Within $stagingRoot $destination) -or $destination.Equals($stagingRoot, $comparison) -or
    (Test-Within $destination $root) -or (Test-Within $root $destination)) {
    throw 'artifactName must be a separate subdirectory of ArtifactStagingDirectory.'
}
Assert-NoLinks $stagingRoot $destination
if ((Test-Path -LiteralPath $destination) -and -not (Test-Path -LiteralPath $destination -PathType Container)) {
    throw "Staging path is not a directory: $destination"
}

Write-Host "Found $($sourceFiles.Count) PowerShell source file(s)."
Import-Module PSScriptAnalyzer -Force -ErrorAction Stop
$findings = @(
foreach ($file in $sourceFiles) {
    $tokens = $null
    $errors = $null
    $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw "PowerShell parsing failed for '$($file.FullName)': $($errors -join '; ')"
    }
    Invoke-ScriptAnalyzer -Path $file.FullName -Severity ($AnalyzerSeverity -split ',')
}
)
if ($SarifDirectory) {
    Import-Module ConvertToSARIF -RequiredVersion '1.0.0' -Force -ErrorAction Stop
    $null = New-Item -ItemType Directory -Path $SarifDirectory -Force
    $sarifPath = Join-Path $SarifDirectory 'psscriptanalyzer.sarif'
    if (Test-Path -LiteralPath $sarifPath) { Remove-Item -LiteralPath $sarifPath -Force }
    $findings | ConvertTo-SARIF -FilePath $sarifPath
    if (-not (Test-Path -LiteralPath $sarifPath -PathType Leaf)) {
        throw "PSScriptAnalyzer did not produce the expected SARIF report: $sarifPath"
    }
    Write-Host '##vso[task.setvariable variable=powershellSarifGenerated]true'
}
if ($findings.Count -gt 0) {
    $findings | Format-Table -AutoSize | Out-String | Write-Host
    throw "PSScriptAnalyzer reported $($findings.Count) issue(s)."
}
foreach ($file in $sourceFiles) {
    if ($file.Extension -eq '.psd1') {
        $data = Import-PowerShellDataFile -LiteralPath $file.FullName
        if ($data -is [Collections.IDictionary] -and $data.Contains('ModuleVersion')) {
            Test-ModuleManifest -Path $file.FullName -ErrorAction Stop | Out-Null
            Write-Host "Validated module manifest: $($file.FullName)"
        }
    }
}

$artifactFiles = @($sourceFiles | Where-Object { -not $testPaths.Contains($_.FullName) })

# Use exact validated non-test paths so CopyFiles cannot include other files.
$patterns = foreach ($file in $artifactFiles) {
    $relative = [IO.Path]::GetRelativePath($root, $file.FullName)
    if ($relative -match '[\x00-\x1f]' -or (-not $IsWindows -and $relative.Contains('\'))) {
        throw "Source path contains characters unsupported by CopyFiles@2: $relative"
    }
    $relative = $relative.Replace('\', '/')
    [regex]::Replace($relative, '[\[\]*?!{}()+@# ]', {
        param($match)
        if ($match.Value -eq '[') { '[[]' }
        elseif ($match.Value -eq ']') { '[]]' }
        elseif ($match.Value -eq '!') { '@(!)' }
        else { '[' + $match.Value + ']' }
    })
}
$copyPatterns = ($patterns -join "`n").Replace('%', '%AZP25').Replace("`r", '%0D').Replace("`n", '%0A')
Write-Host "##vso[task.setvariable variable=almguruPowerShellCopyPatterns]$copyPatterns"
$hasArtifactFiles = if ($artifactFiles.Count -gt 0) { 'true' } else { 'false' }
Write-Host "##vso[task.setvariable variable=almguruPowerShellHasSource]$hasArtifactFiles"

<#
.SYNOPSIS
    Discovers and validates PowerShell build sources.
.DESCRIPTION
    Lints every file selected by the caller, validates module manifests, and
    reports whether build sources exist. CopyFiles handles artifact selection.
.PARAMETER SourceDirectory
    Root directory for source discovery.
.PARAMETER ArtifactStagingDirectory
    Existing artifact staging root for the output folder.
.PARAMETER BuildSpec
    Newline-separated source glob patterns relative to SourceDirectory.
.PARAMETER TestFiles
    Pester test-file glob relative to SourceDirectory, checked for unsafe paths.
.PARAMETER ArtifactName
    Output folder relative to ArtifactStagingDirectory, or empty for its root.
.PARAMETER AnalyzerSeverity
    Comma-separated PSScriptAnalyzer severities that fail validation.
.PARAMETER TemplateFilesPath
    Template checkout excluded from Pester test-mask validation.
.PARAMETER SarifDirectory
    Optional directory in which to create a SARIF report of analyzer findings.
.PARAMETER DestinationOnly
    Revalidate the destination and selected output paths immediately before copying.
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
    [AllowEmptyString()]
    [string]$ArtifactName = 'PowerShell',
    [string]$AnalyzerSeverity = 'Error,Warning',
    [string]$TemplateFilesPath = (Split-Path $PSScriptRoot -Parent),
    [string]$SarifDirectory = '',
    [string]$TestFiles = '**/*.Tests.ps1',
    [switch]$DestinationOnly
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
        & "$PSScriptRoot/Find-GlobFiles.ps1" -SearchPath $root -FilePattern $mask -Strict
    }
)
$pathComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
$seenPaths = [Collections.Generic.HashSet[string]]::new($pathComparer)
$sourceFiles = @($sourceFiles | Where-Object { $seenPaths.Add($_.FullName) })
& "$PSScriptRoot/Find-GlobFiles.ps1" -SearchPath $root -FilePattern $TestFiles -ExcludePath $TemplateFilesPath -Strict | Out-Null
if ($sourceFiles.Count -eq 0) {
    Write-Host 'No PowerShell source files found; skipping lint and staging.'
    Write-Host '##vso[task.setvariable variable=almguruPowerShellHasSource]false'
    return
}
foreach ($file in $sourceFiles) {
    if ($file.Extension -notin @('.ps1', '.psm1', '.psd1')) {
        throw "buildSpec selected a non-PowerShell file: $($file.FullName). Correct the caller's buildSpec masks."
    }
    Assert-NoLinks $root $file.FullName
}

if (($ArtifactName.Length -gt 0 -and [string]::IsNullOrWhiteSpace($ArtifactName)) -or
    [IO.Path]::IsPathRooted($ArtifactName) -or $ArtifactName -match '^[\\/]' -or
    $ArtifactName -match '^[A-Za-z]:' -or $ArtifactName -match '[\r\n]' -or
    @($ArtifactName -split '[\\/]' | Where-Object { $_ -eq '..' }).Count -gt 0) {
    throw "artifactName must be empty or a relative path without '..' segments."
}
$stagingRoot = (Resolve-Path -LiteralPath $ArtifactStagingDirectory).Path
$destination = if ($ArtifactName -eq '') { $stagingRoot } else { [IO.Path]::GetFullPath((Join-Path $stagingRoot $ArtifactName)) }
if (-not (Test-Within $stagingRoot $destination) -or
    (Test-Within $destination $root) -or (Test-Within $root $destination)) {
    throw 'artifactName must be within ArtifactStagingDirectory and separate from the source directory.'
}
Assert-NoLinks $stagingRoot $destination
if ((Test-Path -LiteralPath $destination) -and -not (Test-Path -LiteralPath $destination -PathType Container)) {
    throw "Staging path is not a directory: $destination"
}
foreach ($file in $sourceFiles) {
    $relativePath = [IO.Path]::GetRelativePath($root, $file.FullName)
    Assert-NoLinks $stagingRoot (Join-Path $destination $relativePath)
}
if ($DestinationOnly) {
    $escapedDestination = $destination.Replace('%', '%AZP25').Replace(';', '%3B').Replace("`r", '%0D').Replace("`n", '%0A').Replace(']', '%5D')
    Write-Host "##vso[task.setvariable variable=almguruPowerShellDestination]$escapedDestination"
    return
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
    Invoke-ScriptAnalyzer -Path $file.FullName -Severity ($AnalyzerSeverity -split ',') -ErrorAction Stop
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

Write-Host '##vso[task.setvariable variable=almguruPowerShellHasSource]true'

<#
.SYNOPSIS
    Exercises PowerShell source discovery and build behavior.
.DESCRIPTION
    Uses temporary source trees and installed PSScriptAnalyzer and Pester modules to
    exercise discovery, validation, staging, and test runner failures.
.PARAMETER PesterVersion
    Installed Pester version used for runner checks.
.EXAMPLE
    ./scripts/tests/Invoke-PowerShellBuildTests.ps1 -PesterVersion 5.7.1
#>
[CmdletBinding()]
param([string]$PesterVersion = '5.7.1')
$ErrorActionPreference = 'Stop'
$scripts = Split-Path $PSScriptRoot -Parent
$template = Get-Content -LiteralPath (Join-Path $scripts '../pipelines/lib/build-powershell.yml') -Raw
$build = Join-Path $scripts 'Invoke-PowerShellValidation.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) "powershell-build-$([guid]::NewGuid())"
$source = Join-Path $root 'source'
$staging = Join-Path $root 'staging'
$helper = Join-Path $source 'helper'
$masks = "**/*.ps1`n**/*.psm1`n**/*.psd1"
$buildArguments = @{ SourceDirectory = $source; ArtifactStagingDirectory = $staging }
$checks = 0
function Assert-True {
    param([bool]$Value, [string]$Message)
    if (-not $Value) { throw $Message }
    $script:checks++
}
function Assert-Fails {
    param([scriptblock]$Action, [string]$Message)
    $failed = $false
    try { & $Action } catch { $failed = $true }
    Assert-True $failed $Message
}
function Write-Fixture {
    param([string]$Name, [string]$Content)
    $path = Join-Path $source $Name
    $null = New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force
    Set-Content -LiteralPath $path -Value $Content
}
try {
    Assert-True ($template.Contains('/scripts/Invoke-PowerShellValidation.ps1') -and
        $template.Contains('-BuildSpec $env:ALMGURU_BUILD_SPEC') -and
        $template.Contains('-TestFiles $env:ALMGURU_TEST_FILES') -and
        $template.Contains('ALMGURU_TEST_FILES: ${{ parameters.testFiles }}') -and
        $template.Contains('files: ${{ parameters.testFiles }}')) 'The template must pass the same test mask to validation and Pester.'
    Assert-True ($template.IndexOf('parameters.beforeBuildSteps') -lt $template.IndexOf("displayName: 'Install PSScriptAnalyzer'") -and
        $template.IndexOf("displayName: 'Install PSScriptAnalyzer'") -lt $template.IndexOf("displayName: 'Validate and lint PowerShell source'") -and
        $template.IndexOf("displayName: 'Validate and lint PowerShell source'") -lt $template.IndexOf('template: run-pester-tests.yml') -and
        $template.IndexOf('template: run-pester-tests.yml') -lt $template.IndexOf('task: CopyFiles@2')) 'Build steps must retain their intended order.'
    Assert-True ($template.Contains("Contents: |`n" + '        ${{ parameters.buildSpec }}' + "`n" + '        !${{ parameters.testFiles }}') -and
        $template -match "condition: and\(succeeded\(\), eq\(variables.almguruPowerShellHasSource, 'true'\)\)" -and
        $template -match 'flattenFolders: false' -and $template -notmatch 'PublishPipelineArtifact' -and
        $template -notmatch 'CleanTargetFolder' -and
        $template.Contains('TargetFolder: ''$(almguruPowerShellDestination)''') -and
        $template.IndexOf("displayName: 'Validate PowerShell staging destination'") -gt $template.IndexOf('template: run-pester-tests.yml') -and
        $template.IndexOf("displayName: 'Validate PowerShell staging destination'") -lt $template.IndexOf('task: CopyFiles@2')) 'CopyFiles must use the revalidated destination without cleaning or publishing it.'
    $null = New-Item -ItemType Directory -Path $source, $staging, "$helper/scripts", "$root/scripts" -Force
    $empty = & $build @buildArguments 6>&1 | Out-String
    Assert-True ($empty -match 'almguruPowerShellHasSource\]false') 'Default masks with no files must skip.'
    $empty = & $build @buildArguments -BuildSpec '**/*.ps1' 6>&1 | Out-String
    Assert-True ($empty -match 'almguruPowerShellHasSource\]false') 'Unmatched masks must skip.'
    Assert-True (-not (Test-Path (Join-Path $staging 'PowerShell'))) 'Empty discovery must not create the destination.'
    $empty = & $build @buildArguments -BuildSpec 'missing' 6>&1 | Out-String
    Assert-True ($empty -match 'almguruPowerShellHasSource\]false') 'Missing literal path must skip.'
    Assert-Fails { & $build @buildArguments -BuildSpec '../*.ps1' } 'Traversal masks must fail.'
    Assert-Fails { & $build @buildArguments -BuildSpec 'missing' -TestFiles '../*.Tests.ps1' } 'Traversal test masks must fail even when no build sources match.'
    Copy-Item -LiteralPath (Join-Path $scripts 'Find-GlobFiles.ps1') -Destination "$helper/scripts/Find-GlobFiles.ps1"
    Copy-Item -LiteralPath (Join-Path $scripts 'Find-GlobFiles.ps1') -Destination "$root/scripts/Find-GlobFiles.ps1"
    Write-Fixture 'root.ps1' 'Write-Output "root"'
    Assert-Fails { & $build @buildArguments -BuildSpec 'root.ps1' -TestFiles '../*.Tests.ps1' } 'Traversal test masks must fail when build sources exist.'
    Write-Fixture 'nested/module.psm1' 'function Get-Sample { "sample" }'
    Write-Fixture 'nested/settings.psd1' "@{ Value = 'sample' }"
    Write-Fixture 'nested/data.txt' 'companion'
    Write-Fixture 'special [bracket]/!+ [ok]%0A.ps1' 'Write-Output "special"'
    Write-Fixture 'special [bracket]/x+ [ok]%0A.ps1' 'Write-Output "sibling"'
    Write-Fixture 'helper/hidden.ps1' 'Write-Output "helper"'
    $step = [regex]::Match($template, "(?m)^  - pwsh: \|\r?\n(?<body>(?: {6}[^\r\n]*\r?\n|[ \t]*\r?\n)*)^    displayName: 'Validate and lint PowerShell source'")
    Assert-True $step.Success 'The validation step must be present.'
    $stepScript = [scriptblock]::Create(($step.Groups['body'].Value -replace '(?m)^ {6}', ''))
    $destinationStep = [regex]::Match($template, "(?m)^  - pwsh: \|\r?\n(?<body>(?: {6}[^\r\n]*\r?\n|[ \t]*\r?\n)*)^    displayName: 'Validate PowerShell staging destination'")
    Assert-True $destinationStep.Success 'The pre-copy destination validation step must be present.'
    $destinationStepScript = [scriptblock]::Create(($destinationStep.Groups['body'].Value -replace '(?m)^ {6}', ''))
    $values = @{
        BUILD_SOURCESDIRECTORY = $source
        BUILD_ARTIFACTSTAGINGDIRECTORY = $staging
        AGENT_TEMPDIRECTORY = $root
        ALMGURU_BUILD_SPEC = 'root.ps1'
        ALMGURU_TEST_FILES = '**/*.Tests.ps1'
        ALMGURU_ARTIFACT_NAME = 'PowerShell'
        ALMGURU_SCRIPT_ANALYZER_SEVERITY = 'Error,Warning'
        ALMGURU_TEMPLATE_FILES_PATH = (Split-Path $scripts -Parent)
    }
    $old = @{}
    try {
        foreach ($name in $values.Keys) {
            $old[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $values[$name])
        }
        $stepOutput = & $stepScript 6>&1 | Out-String
        Assert-True ($stepOutput -match 'almguruPowerShellHasSource\]true' -and
            $stepOutput -match 'powershellSarifGenerated\]true' -and
            (Test-Path -LiteralPath (Join-Path $root 'powershell-sarif/psscriptanalyzer.sarif'))) 'The template step must validate and create a SARIF report.'
        [Environment]::SetEnvironmentVariable('ALMGURU_ARTIFACT_NAME', '')
        $destinationOutput = & $destinationStepScript 6>&1 | Out-String
        Assert-True ($destinationOutput.Contains("##vso[task.setvariable variable=almguruPowerShellDestination]$staging")) 'The template must pass an empty artifact name through to root staging.'
        if (-not $IsWindows) {
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $staging 'root.ps1') -Target (Join-Path $source 'root.ps1')
            Assert-Fails { & $destinationStepScript } 'A link created after initial validation must fail before copying.'
            Remove-Item -LiteralPath (Join-Path $staging 'root.ps1') -Force
        }
        [Environment]::SetEnvironmentVariable('ALMGURU_BUILD_SPEC', '')
        $stepOutput = & $stepScript 6>&1 | Out-String
        Assert-True ($stepOutput -match 'almguruPowerShellHasSource\]false' -and
            $stepOutput -match 'powershellSarifGenerated\]false' -and
            $stepOutput -notmatch 'powershellSarifGenerated\]true') 'The template step must skip a blank selection and reset SARIF publication.'
    }
    finally {
        foreach ($name in $old.Keys) { [Environment]::SetEnvironmentVariable($name, $old[$name]) }
    }
    Assert-Fails { & $build @buildArguments -BuildSpec '**/*' } 'Broad masks selecting non-PowerShell files must fail analysis rather than silently filtering files.'
    Assert-Fails { & $build @buildArguments -BuildSpec 'nested/data.txt' } 'An explicitly selected non-PowerShell file must fail analysis.'
    $discovery = & $build @buildArguments -BuildSpec "**/*.psm1`n**/*.psd1`nroot.ps1`n**/!+*" -TemplateFilesPath $helper 6>&1 | Out-String
    Assert-True ($discovery -match 'Found 4 PowerShell source file\(s\)') 'Masks must select the intended PowerShell sources.'
    $empty = & $build @buildArguments -BuildSpec '' 6>&1 | Out-String
    Assert-True ($empty -match 'almguruPowerShellHasSource\]false') 'Explicit blank masks must skip existing sources.'
    $allSources = & $build @buildArguments -BuildSpec $masks -TemplateFilesPath $helper -AnalyzerSeverity 'Error' 6>&1 | Out-String
    Assert-True ($allSources -match 'Found 7 PowerShell source file\(s\)') 'Build masks must select sources without implicit helper-checkout filtering.'
    Write-Fixture 'case/Foo.ps1' 'Write-Output "upper"'
    if (-not (Test-Path -LiteralPath (Join-Path $source 'case/foo.ps1'))) {
        Write-Fixture 'case/foo.ps1' 'Write-Output "lower"'
        $cases = & $build @buildArguments -BuildSpec "**/Foo.ps1`n**/foo.ps1" 6>&1 | Out-String
        Assert-True ($cases -match 'Found 2 PowerShell source file\(s\)') 'Case-distinct paths must both be retained and overlapping masks deduplicated.'
    }
    $null = New-Item -ItemType Directory -Path (Join-Path $staging 'nested/output') -Force
    Set-Content -LiteralPath (Join-Path $staging 'unrelated.txt') -Value 'preserve root'
    Set-Content -LiteralPath (Join-Path $staging 'nested/output/unrelated.txt') -Value 'preserve nested'
    foreach ($artifact in @('', '.', 'nested/output')) {
        $destinationResult = & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName $artifact -DestinationOnly 6>&1 | Out-String
        $expectedDestination = if ($artifact -in @('', '.')) { $staging } else { Join-Path $staging 'nested/output' }
        Assert-True ($destinationResult.Contains("##vso[task.setvariable variable=almguruPowerShellDestination]$expectedDestination")) 'The validated destination must select the staging root or relative folder.'
        $null = & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName $artifact 6>&1
        Assert-True ((Test-Path -LiteralPath (Join-Path $staging 'unrelated.txt')) -and
            (Test-Path -LiteralPath (Join-Path $staging 'nested/output/unrelated.txt'))) 'Validation must preserve unrelated staged files.'
    }
    foreach ($artifact in @('percent%0A', 'percent%3B', 'percent%5D', 'percent%AZP25', 'folder;name', 'folder]name')) {
        $result = & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName $artifact -DestinationOnly 6>&1 | Out-String
        $encoded = ($result -split '\r?\n' | Where-Object { $_ -like '##vso[[]task.setvariable variable=almguruPowerShellDestination]*' }).Substring('##vso[task.setvariable variable=almguruPowerShellDestination]'.Length)
        $decoded = $encoded.Replace('%3B', ';').Replace('%0D', "`r").Replace('%0A', "`n").Replace('%5D', ']').Replace('%AZP25', '%')
        Assert-True ($decoded -ceq (Join-Path $staging $artifact)) "Logging command must preserve the validated destination: $artifact"
    }
    foreach ($artifact in @('..', 'nested/../output', '../outside', '/tmp/outside', '\outside', 'C:\outside', 'C:outside', '  ')) {
        Assert-Fails { & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName $artifact -DestinationOnly } "Unsafe destination must fail: $artifact"
    }
    Assert-Fails { & $build -SourceDirectory $source -ArtifactStagingDirectory $source -BuildSpec 'root.ps1' -ArtifactName '' -DestinationOnly } 'Staging over source must fail.'
    if (-not $IsWindows) {
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $source 'link.ps1') -Target (Join-Path $source 'root.ps1')
        Assert-Fails { & $build @buildArguments -BuildSpec 'link.ps1' } 'Symbolic link source files must fail.'
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $staging 'linked') -Target $source
        Assert-Fails { & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName 'linked' } 'Symbolic link destinations must fail.'
        $null = New-Item -ItemType Directory -Path (Join-Path $staging 'link-output') -Force
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $staging 'link-output/nested') -Target (Join-Path $source 'nested')
        Assert-Fails { & $build @buildArguments -BuildSpec 'nested/module.psm1' -ArtifactName 'link-output' -DestinationOnly } 'Source-relative output through a symbolic link must fail before copying.'
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $staging 'link-output/root.ps1') -Target (Join-Path $source 'root.ps1')
        Assert-Fails { & $build @buildArguments -BuildSpec 'root.ps1' -ArtifactName 'link-output' -DestinationOnly } 'An existing symbolic link output file must fail before copying.'
    }
    Write-Fixture 'bad.psd1' "@{ ModuleVersion = 'not-a-version' }"
    Assert-Fails { & $build @buildArguments -BuildSpec 'bad.psd1' -AnalyzerSeverity 'Error' } 'Invalid manifests must fail.'
    Write-Fixture 'bad.ps1' 'function Broken {'
    Assert-Fails { & $build @buildArguments -BuildSpec 'bad.ps1' -AnalyzerSeverity 'Error' } 'Analyzer syntax errors must fail.'
    Write-Fixture 'lint.ps1' 'Write-Host "lint failure"'
    $failureSarif = Join-Path $root 'failure-sarif'
    Assert-Fails { & $build @buildArguments -BuildSpec 'lint.ps1' -AnalyzerSeverity 'Warning' -SarifDirectory $failureSarif } 'Analyzer findings must fail.'
    [string]$sarif = Get-Content -LiteralPath (Join-Path $failureSarif 'psscriptanalyzer.sarif') -Raw
    Assert-True ($sarif -match 'PSAvoidUsingWriteHost') 'Analyzer findings must be reported to SARIF before failure.'
    Write-Fixture 'test/Fail.Tests.ps1' "Describe 'Failure' { It 'fails' { 1 | Should -Be 2 } }"
    $runner = Join-Path $scripts 'Invoke-TestRunner.ps1'
    $adapter = Join-Path $scripts 'Invoke-PesterRunner.ps1'
    $null = & $runner -SearchPath $source -FilePattern 'test/*.Tests.ps1' -ResultsDirectory (Join-Path $root 'results') `
        -TestRunnerCommand $adapter -TestResultsArguments "NUnitXml $PesterVersion" -NoTestsExitCode 11 6>&1
    Assert-True ($LASTEXITCODE -ne 0) 'A discovered failing Pester test must fail.'
    $noFiles = & $runner -SearchPath $source -FilePattern 'missing/*.Tests.ps1' -ResultsDirectory (Join-Path $root 'empty-results') `
        -TestRunnerCommand $adapter -TestResultsArguments "NUnitXml $PesterVersion" 6>&1 | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $noFiles -match 'almguruTestRunnerNoTests\]true' -and
        -not (Test-Path (Join-Path $root 'empty-results'))) 'No-test discovery must skip execution and publishing.'
    Write-Fixture 'Pass.Tests.ps1' "Describe 'Default' { It 'passes' { 1 | Should -Be 1 } }"
    Write-Fixture 'test/Pass.Spec.ps1' "Describe 'Custom' { It 'passes' { 1 | Should -Be 1 } }"
    $testOnlyDestination = Join-Path $staging 'test-only'
    $null = New-Item -ItemType Directory -Path $testOnlyDestination -Force
    Set-Content -LiteralPath (Join-Path $testOnlyDestination 'Stale.Tests.ps1') -Value 'preserve existing file'
    $testOnly = & $build @buildArguments -BuildSpec 'Pass.Tests.ps1' -ArtifactName 'test-only' 6>&1 | Out-String
    Assert-True ($testOnly -match 'Found 1 PowerShell source file\(s\)' -and
        (Test-Path -LiteralPath (Join-Path $testOnlyDestination 'Stale.Tests.ps1'))) 'A test-only selection must be analyzed without deleting existing artifacts.'
    foreach ($mask in @('**/*.Tests.ps1', '**/*.Spec.ps1')) {
        $selection = "root.ps1`nPass.Tests.ps1`ntest/Pass.Spec.ps1"
        $options = if ($mask -eq '**/*.Tests.ps1') { @{} } else { @{ TestFiles = $mask } }
        $output = & $build @buildArguments -BuildSpec $selection -ArtifactName 'scripts' @options 6>&1 | Out-String
        Assert-True ($output -match 'Found 3 PowerShell source file\(s\)') 'Both masks must analyze every selected source with the scripts output folder.'
        $run = & $runner -SearchPath $source -FilePattern $mask -ResultsDirectory (Join-Path $root "mask-$($options.Count)") `
            -TestRunnerCommand $adapter -TestResultsArguments "NUnitXml $PesterVersion" 6>&1 | Out-String
        $expectedExit = if ($options.Count -eq 0) { 1 } else { 0 }
        Assert-True ($LASTEXITCODE -eq $expectedExit -and $run -match 'Pass\.(Tests|Spec)\.ps1') 'Excluded test sources must remain discoverable and executable by Pester.'
    }
    Write-Fixture 'lint.Tests.ps1' 'Write-Host "test lint failure"'
    $testSarif = Join-Path $root 'test-sarif'
    Assert-Fails { & $build @buildArguments -BuildSpec 'lint.Tests.ps1' -SarifDirectory $testSarif } 'Excluded tests must still fail analysis.'
    Assert-True ((Get-Content -LiteralPath (Join-Path $testSarif 'psscriptanalyzer.sarif') -Raw) -match 'PSAvoidUsingWriteHost') 'Excluded test findings must remain in SARIF.'
    Write-Host "Passed $checks PowerShell build checks."
}
finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}

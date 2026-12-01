# Azure DevOps Pipeline Templates

This directory contains reusable Azure DevOps YAML pipeline templates for common build and deployment tasks.

## Templates Overview

| Template | Purpose | Key Features |
|----------|---------|--------------|
| [build-dotnet.yml](#build-dotnet-template) | Build, test, and publish .NET projects | Multi-framework support, code signing, test coverage reporting |
| [build-powershell.yml](#build-powershell-template) | Lint, test, and stage PowerShell scripts and modules | PSScriptAnalyzer, shared Pester execution, artifact staging |
| [azure-cli.yml](#azure-cli-template) | Execute Azure CLI commands | Multi-script support, configurable environments |
| [azure-powershell.yml](#azure-powershell-template) | Execute Az PowerShell scripts | Service-connection authentication, inline/file scripts, configurable Az versions |
| [bicep-deploy.yml](#bicep-deploy-template) | Deploy Azure Bicep templates | Multi-scope deployment, automatic output variables |
| [docker.yml](#docker-build-template) | Build and push Docker images | Multi-image support, configurable registries |
| [run-acceptance-tests.yml](#run-acceptance-tests-template) | Run acceptance tests | .NET and Pester support, Key Vault integration, custom hooks |
| [run-pester-tests.yml](#shared-pester-tests-template) | Run Pester suites | Shared Pester install, authenticated execution, NUnit results |
| [use-template-files.yml](#use-template-files-template) | Checkout template repository | Template resource management |

## Required Repository Setup

All examples in this documentation require the templates repository to be referenced as `almguru-templates`. Add this to your pipeline's resources section:

```yaml
resources:
  repositories:
  - repository: almguru-templates
    type: github
    name: almguru/build-templates
    endpoint: MyGitHubServiceConnection
    ref: main
```

## Build .NET Template

**Location:** `pipelines/lib/build-dotnet.yml`

A comprehensive template for building, testing, publishing, and packaging .NET projects with support for multi-framework scenarios, code signing, coverage reporting, and artifact staging.

The template installs the .NET 11 SDK by default. Set `versionSpec` to use a different SDK version. Install any older runtimes required by your tests separately.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `buildAction` | string | `'build'` | Action to perform: `build` (compile only) or `publish` (compile and package for deployment) |
| `buildSpec` | string | `''` | Project or solution file(s) to build. Supports wildcards and multiple projects |
| `buildConfiguration` | string | `'Release'` | Build configuration (`Debug` or `Release`) |
| `buildAdditionalArguments` | string | `''` | Additional arguments passed to `dotnet build/publish` commands |
| `buildNoRestoreArgument` | string | `''` | Arguments to skip restore if already performed |
| `buildVersionProperties` | string | `'Version=$(GitVersion_SemVer);...'` | MSBuild properties for versioning. Uses GitVersion variables |
| `feedsToUse` | string | `'none'` | NuGet feed strategy: `none` (no restore), `config` (nuget.config), `select` (specific VSTS feed) |
| `vstsFeed` | string | `'innersource'` | VSTS feed name when `feedsToUse` is `'select'` |
| `testSpec` | string | `''` | Glob pattern to locate compiled test assemblies in artifacts (e.g., `'**/*Tests.dll'`, `'**/bin/Release/**/*Tests.dll'`) |
| `unitTestArguments` | string | `''` | Additional arguments for `dotnet test` command |
| `unitTestUseMicrosoftTestingPlatform` | boolean | `true` | Unit test runner mode: `true` for Microsoft Testing Platform (modern, direct CLI with TRX/Cobertura), `false` for DotNetCoreCLI task with VSTest mode (legacy projects, XPlat Code Coverage) |
| `dotNetUnitTestFilterOption` | string | `''` | Unit test filtering option for VSTest mode only (e.g., `'--filter "Category=Unit"'`). Only applied when `unitTestUseMicrosoftTestingPlatform` is `false` |
| `beforeTestsSteps` | stepList | `[]` | Custom steps to execute before running tests |
| `zipAfterPublish` | boolean | `true` | Whether to zip published output folders |
| `deploymentFolder` | string | `'app'` | Subfolder within artifact staging directory for deployment artifacts |
| `beforePublishSteps` | stepList | `[]` | Custom steps to execute before publish |
| `publishNuGetPackages` | boolean | `false` | Whether to publish .nupkg packages as artifacts |
| `nuGetPackagesPublishingFilter` | string | `'**/*.nupkg\n!/**/*.symbols.nupkg'` | Glob pattern for packages to publish |
| `nuGetPackagesDeploymentFolder` | string | `'packages'` | Subfolder within artifact staging directory for NuGet packages |
| `signFiles` | string | `''` | File glob pattern for files to sign. Leave empty to skip signing |
| `codeSigningServiceConnection` | string | `''` | Azure service connection for Key Vault access |
| `codeSigningKeyVaultName` | string | `''` | Azure Key Vault name containing signing certificate |
| `codeSigningCertificateSecretName` | string | `''` | Key Vault secret name containing the base64-encoded certificate |
| `versionSpec` | string | `'11.x'` | .NET SDK version to install |
| `nuGetVersionSpec` | string | `'8.x'` | NuGet tool version to install |
| `beforeBuildSteps` | stepList | `[]` | Custom steps to execute before build |

### Features

- **Multi-Action Support:** Build-only or build+publish workflows
- **Flexible Feed Management:** Support for multiple NuGet feed strategies
- **Code Coverage:** Automatic code coverage collection in Cobertura format
- **Code Signing:** Optional Authenticode signing with Azure Key Vault integration
- **Symbol Publishing:** Automatic PDB publishing to symbol server
- **Artifact Organization:** Structured artifact staging with separate folders for binaries and packages
- **Test Publishing:** Automatic test results publishing in VSTest format
- **Extensibility:** Before/after hooks at critical pipeline stages
- **Version Management:** GitVersion integration for semantic versioning

### Usage Examples

#### Basic Build

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildSpec: 'src/MyApp.csproj'
    testSpec: '**/*Tests.dll'
```

#### Build and Publish with NuGet Packages

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildAction: 'publish'
    buildSpec: 'src/MyApp.sln'
    testSpec: '**/bin/Release/**/*Tests.dll'
    publishNuGetPackages: true
    zipAfterPublish: true
```

#### Build with Code Signing

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildSpec: 'src/MyApp.csproj'
    buildConfiguration: 'Release'
    signFiles: '**/*.exe|**/*.dll'
    codeSigningServiceConnection: 'azure-key-vault-connection'
    codeSigningKeyVaultName: 'my-keyvault'
    codeSigningCertificateSecretName: 'CodeSigningCert'
```

#### Build with Custom Feed and Build Arguments

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildSpec: 'src/MyApp.sln'
    feedsToUse: 'select'
    vstsFeed: 'my-custom-feed'
    buildConfiguration: 'Release'
    buildAdditionalArguments: '--property:TreatWarningsAsErrors=true'
    testSpec: '**/bin/Release/**/*Tests.dll'
    unitTestArguments: '--filter Category=Unit'
```

#### Build with Test Hooks

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildSpec: 'src/**/*.csproj'
    testSpec: '**/*Tests.dll'
    unitTestArguments: '--filter Category!=Integration'
    beforeTestsSteps:
      - script: |
          echo "Preparing test environment"
          docker run --name test-db -d postgres:latest
        displayName: 'Start Test Database'
```

#### Build Using VSTest Mode (Legacy Projects)

For projects requiring VSTest runner instead of Microsoft Testing Platform:

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildSpec: 'src/MyApp.csproj'
    testSpec: 'src/MyApp.csproj'
    unitTestUseMicrosoftTestingPlatform: false
    dotNetUnitTestFilterOption: '--filter "Category!=Integration"'
    unitTestArguments: '--verbosity detailed'
```

**When to use VSTest mode:**
- Legacy .NET Framework projects
- Projects requiring xUnit or NUnit with specific runners
- When you need to use the XPlat Code Coverage data collector instead of Microsoft Testing Platform's built-in coverage support (both modes can emit Cobertura format)

#### Full CI/CD Pipeline with Code Signing and Publishing

```yaml
- template: pipelines/lib/build-dotnet.yml@almguru-templates
  parameters:
    buildAction: 'publish'
    buildSpec: 'src/MyApp.sln'
    buildConfiguration: 'Release'
    versionSpec: '11.x'
    feedsToUse: 'select'
    vstsFeed: 'innersource'
    testSpec: '**/bin/Release/**/*Tests.dll'
    signFiles: '**/*.exe'
    codeSigningServiceConnection: 'AzureKeyVaultConnection'
    codeSigningKeyVaultName: 'my-keyvault'
    codeSigningCertificateSecretName: 'CodeSigningCert'
    publishNuGetPackages: true
    zipAfterPublish: true
    deploymentFolder: 'app'
    nuGetPackagesDeploymentFolder: 'packages'
```

## Build PowerShell Template

**Location:** `pipelines/lib/build-powershell.yml`

Validates and lints PowerShell scripts and modules, runs Pester unit tests, and stages the selected sources. Since PowerShell is interpreted, validation and linting take the place of a compile step. By default, PSScriptAnalyzer errors and warnings fail the build; callers can select the severities with `scriptAnalyzerSeverity`. Module manifests in the build path are identified by their `ModuleVersion` metadata and validated.

Pester tests run through `run-pester-tests.yml`, which is also used by the acceptance-test template. Unit and acceptance test suites therefore share runtime installation, authentication-aware execution, filtering, and NUnit result publishing.

The template also converts PSScriptAnalyzer findings to SARIF and publishes them with `AdvancedSecurity-Publish@1` when GitHub Advanced Security is enabled for the Azure Repos repository. The check is implemented by `scripts/Get-AdvancedSecurityEnabled.ps1`, which returns a Boolean; the template sets the pipeline variable and skips publication for other repository providers or when Advanced Security is disabled. The enablement check uses `$(System.AccessToken)`; allow the pipeline scripts to access the OAuth token. SARIF publication does not change the configured analyzer severities that determine whether the build fails.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `templateRepositoryResourceName` | string | `'almguru-templates'` | Repository alias containing the shared Pester runner scripts; use `self` when those scripts are in the current repository |
| `templateRepositoryLocalPath` | string | `''` | Optional checkout path for the shared Pester runner scripts; defaults to the resource name |
| `buildSpec` | string | `**/*.ps1`, `**/*.psm1`, `**/*.psd1` | Newline-separated include globs relative to `$(Build.SourcesDirectory)` |
| `testFiles` | string | `'**/*.Tests.ps1'` | Glob relative to `$(Build.SourcesDirectory)` selecting Pester tests and excluding them from artifact staging |
| `pesterVersion` | string | `'latest'` | Latest stable Pester or an exact stable version, 5 or newer |
| `scriptAnalyzerSeverity` | object | `['Error', 'Warning']` | PSScriptAnalyzer severities that fail the build |
| `unitTestArguments` | string | `''` | Supported Pester options forwarded to the shared acceptance-test runner |
| `artifactName` | string | `'PowerShell'` | Relative output folder under `$(Build.ArtifactStagingDirectory)`; empty selects the root |
| `beforeBuildSteps` | stepList | `[]` | Custom steps before validation and linting |
| `beforeTestsSteps` | stepList | `[]` | Custom steps before Pester unit tests |

The template uses `$(Build.SourcesDirectory)` as the consumer checkout; explicitly check out `self` to `s` when using multiple repositories. `templateRepositoryResourceName` normally uses `almguru-templates`; set it to `self` when helper scripts are in the consumer repository. Set `templateRepositoryLocalPath` for a non-default helper checkout.

`buildSpec` selects the files to analyze and copy, preserving their paths relative to the consumer root; `**/` includes root files. Every match is validated: selecting a non-PowerShell file fails the build instead of silently filtering it out. Callers must supply include masks for `.ps1`, `.psm1`, and `.psd1` files and scope them to the intended source folders, including avoiding a nested helper checkout if it should not be packaged. If no sources match, linting and staging are skipped. If no tests match, Pester execution and result publishing are skipped. Paths must stay inside their respective roots and symbolic-link build paths are rejected. The output is staged under `$(Build.ArtifactStagingDirectory)/${{ parameters.artifactName }}`; set `artifactName: ''` to stage at the root. Absolute paths and `..` path segments are rejected; the caller handles artifact publishing.

Build and test hooks run before their respective discovery phases. Tool installation may run even when no files match; tests are discovered independently of source files.

Files matching `testFiles` still receive parsing and PSScriptAnalyzer checks when
selected by `buildSpec`, but are never staged. A custom mask replaces the default
for both Pester discovery and artifact exclusion; files outside that mask keep
their normal staging behavior. `CopyFiles@2` receives `buildSpec` directly as its
include patterns followed by `!${{ parameters.testFiles }}` as an exclusion.
Analysis does not exclude tests. If all selected sources are tests, analysis and
Pester still run and CopyFiles has no files to copy.
Existing staging contents are not cleaned. Selected files overwrite files at the
same paths; unrelated files remain, even when only test files are selected.

Callers are responsible for masks that work for both discovery and CopyFiles:
use explicit relative paths and `**/` for recursive matching, with casing that
matches the files on case-sensitive agents. For example, prefer
`tests/**/*.Tests.ps1` over a basename-only `*.Tests.ps1`. The template does not
rewrite masks or infer which files the caller intended.

### Usage Example

```yaml
steps:
  - checkout: self
    path: s
  - template: pipelines/lib/build-powershell.yml@almguru-templates
    parameters:
      buildSpec: |
        src/MyModule/**/*.ps1
        src/MyModule/**/*.psm1
        src/MyModule/**/*.psd1
      testFiles: 'tests/**/*.Tests.ps1'
      pesterVersion: '5.7.1'
      artifactName: 'MyPowerShellModule'
      unitTestArguments: '-TagFilter Unit -Output Detailed'
```

For an optional repository-wide build with a custom test naming convention and
the caller's existing `scripts` artifact folder:

```yaml
  - template: pipelines/lib/build-powershell.yml@almguru-templates
    parameters:
      testFiles: '**/*.Spec.ps1'
      artifactName: 'scripts'
```

Omit these parameters to retain the `**/*.Tests.ps1` test convention and
`PowerShell` output folder. Artifact publishing remains the caller's responsibility.

## Shared Pester Tests Template

**Location:** `pipelines/lib/run-pester-tests.yml`

Shared Pester lifecycle used by `build-powershell.yml` and the Pester runtime in `run-acceptance-tests.yml`. It installs the requested stable Pester version, invokes the common `Invoke-TestRunner.ps1` / `Invoke-PesterRunner.ps1` scripts, routes optional Azure authentication through the selected Azure task, and publishes NUnit test results. Existing Pester XML reports are removed from the results directory before each run; other contents are preserved.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `repositoryResourceName` | string | `'almguru-templates'` | Repository resource containing shared runner scripts |
| `repositoryLocalPath` | string | `''` | Optional helper repository checkout path |
| `searchPath` | string | `'$(Build.SourcesDirectory)'` | Directory searched for the test files |
| `files` | string | `'**/*.Tests.ps1'` | Pester test-file glob relative to `searchPath` |
| `pesterVersion` | string | `'latest'` | Latest stable Pester or an exact stable version, 5 or newer |
| `resultsDirectory` | string | `''` | Results directory; relative paths resolve from `$(Pipeline.Workspace)`, while empty creates an isolated agent temp directory |
| `testRunTitle` | string | `'Pester tests'` | Test run title shown in Azure Pipelines |
| `arguments` | string | `''` | Supported Pester options |
| `azureSubscription` | string | `''` | Optional Azure Resource Manager service connection |
| `azureTool` | string | `'auto'` | Authenticated tool: `auto`, `cli`, or `powershell` |
| `azurePowerShellVersion` | string | `'latest'` | Az PowerShell version for authenticated execution |
| `beforeTestsSteps` | stepList | `[]` | Custom steps before Pester runs |
| `afterTestsSteps` | stepList | `[]` | Custom steps after result publishing |
| `environment` | object | `{}` | Environment variables passed to the test process |
| `excludePath` | string | `''` | Optional helper directory excluded from test discovery |

`run-acceptance-tests.yml` performs acceptance-specific setup such as Key Vault retrieval before calling this template. `build-powershell.yml` calls it directly for unit tests.
When no test files match or no tests are selected, the test run succeeds without publishing results. Actual test and discovery failures remain fatal.

## Azure CLI Template

**Location:** `pipelines/lib/azure-cli.yml`

A reusable template for executing Azure CLI commands in Azure DevOps pipelines with configurable script types and execution options.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `connectionType` | string | `'azureRM'` | Service connection type: `azureRM` (Azure Resource Manager) or `azureDevOps` (Azure DevOps) |
| `serviceConnection` | string | `''` | Service connection name matching `connectionType` |
| `azureSubscription` | string | `''` | **Obsolete legacy parameter.** Azure RM fallback when `serviceConnection` is empty; may be removed in future versions |
| `defaultDisplayName` | string | `'Azure CLI script'` | Default display name for the task |
| `defaultScriptType` | string | `'bash'` | Default script type (`bash`, `ps`, `pscore`, `batch`) |
| `script` | object | `{}` | Script configuration object |

The template uses [`AzureCLI@3`](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/azure-cli-v3?view=azure-pipelines). `connectionType` defaults to `azureRM`; the template passes `serviceConnection` to the task's `azureSubscription` input for `azureRM`, or to `azureDevOpsServiceConnection` for `azureDevOps`. Ensure the named service connection matches the selected type. Azure DevOps connections use workload identity.

For Azure RM callers, `azureSubscription` remains supported as an obsolete parameter for backward compatibility and may be removed in future versions. Prefer `serviceConnection` for all new and updated pipelines. When both `serviceConnection` and `azureSubscription` are set, `serviceConnection` takes precedence; `azureSubscription` is used only when `serviceConnection` is empty. Azure DevOps mode uses `serviceConnection`.

### Script Object Properties

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `type` | string | No | Script type (overrides `defaultScriptType`) |
| `location` | string | No | Script location (`inlineScript` or `scriptPath`) |
| `script` | string | Yes | Script content or file path |
| `arguments` | string | No | Arguments for script files |
| `displayName` | string | No | Custom display name |
| `workingDirectory` | string | No | Working directory (defaults to `$(System.DefaultWorkingDirectory)`) |
| `addSpnToEnvironment` | boolean | No | Add service principal to environment variables |

### Usage Example

```yaml
- template: pipelines/lib/azure-cli.yml@almguru-templates
  parameters:
    serviceConnection: 'my-azure-connection'
    script:
      type: 'bash'
      location: 'inlineScript'
      script: |
        az group list --output table
        az account show
      displayName: 'List Resource Groups'
```

To use an Azure DevOps service connection instead:

```yaml
- template: pipelines/lib/azure-cli.yml@almguru-templates
  parameters:
    connectionType: 'azureDevOps'
    serviceConnection: 'my-azure-devops-connection'
    script:
      type: 'bash'
      location: 'inlineScript'
      script: |
        az devops project list --organization https://dev.azure.com/my-organization
```

## Azure PowerShell Template

**Location:** `pipelines/lib/azure-powershell.yml`

Runs scripts using [`AzurePowerShell@5`](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/azure-powershell-v5).
The task authenticates Az PowerShell through an Azure Resource Manager service
connection; scripts do not need `Connect-AzAccount`. It does **not** run
`az login` or authenticate Azure CLI.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `serviceConnection` | string | `''` | Required Azure Resource Manager service connection |
| `defaultDisplayName` | string | `'Azure PowerShell script'` | Display name when absent from `script` |
| `azurePowerShellVersion` | string | `'latest'` | Latest installed Az version, or an exact version such as `'14.4.0'` |
| `pwsh` | boolean | `true` | Use PowerShell Core on Windows as well as Linux |
| `script` | object | `{}` | Required script configuration below |
| `environment` | object | `{}` | Environment variables for the authenticated script |

`latest` means the latest **installed** Az version, not the latest release from
PowerShell Gallery. Ensure the agent provides PowerShell and the required Az
modules/version. Version wildcards and prereleases are not supported.

### Script Object Properties

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `location` | string | No | `inlineScript` (default) or `scriptPath` |
| `script` | string | Yes | Inline PowerShell code or a `.ps1` file path |
| `arguments` | string | No | PowerShell arguments for file scripts only; quote values containing spaces |
| `displayName` | string | No | Custom display name |
| `workingDirectory` | string | No | Defaults to `$(System.DefaultWorkingDirectory)`; when explicitly set, file paths are prefixed with this directory |

The CLI-only `type` and `addSpnToEnvironment` properties do not apply.
This is a thin task wrapper: input validation is handled by AzurePowerShell@5,
with no extra validation task. PowerShell terminating errors fail execution.
AzurePowerShell dot-sources file scripts; for executables or runners that return
exit codes, use an inline call followed by `exit $LASTEXITCODE`, as the acceptance
template does, or explicitly throw on failure in your script.

### Usage Examples

```yaml
- template: pipelines/lib/azure-powershell.yml@almguru-templates
  parameters:
    serviceConnection: 'my-azure-connection'
    script:
      displayName: 'List resource groups'
      script: |
        Get-AzContext
        Get-AzResourceGroup
    environment:
      TARGET_ENVIRONMENT: 'Staging'
```

For a checked-out script accepting a `ResourceGroupName` parameter:

```yaml
- template: pipelines/lib/azure-powershell.yml@almguru-templates
  parameters:
    serviceConnection: 'my-azure-connection'
    azurePowerShellVersion: '14.4.0'
    script:
      location: 'scriptPath'
      script: 'scripts/Test-Resources.ps1'
      arguments: '-ResourceGroupName "my-resource-group"'
      workingDirectory: '$(Build.SourcesDirectory)'
```

## Bicep Deploy Template

**Location:** `pipelines/lib/bicep-deploy.yml`

Template for deploying Azure Bicep templates across different scopes (Subscription, Resource Group, Management Group, or Tenant) using [`BicepDeploy@0`](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/bicep-deploy-v0?view=azure-pipelines), while preserving backward-compatible parameter and output behavior.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `azureSubscription` | string | Required | Azure service connection name |
| `repositoryResourceName` | string | `'almguru-templates'` | Repository resource for automatic legacy helper setup; use `self` when the helpers are in the pipeline repository |
| `repositoryLocalPath` | string | `''` | Helper checkout path relative to `$(Pipeline.Workspace)`; falls back to `repositoryResourceName` |
| `type` | string | `""` | Optional passthrough to `BicepDeploy@0` `type` input. When empty, task default is used |
| `operation` | string | `""` | Optional passthrough to `BicepDeploy@0` `operation` input. When empty, task default is used |
| `deploymentScope` | string | `'Subscription'` | Deployment scope (`Subscription`, `ResourceGroup`, `ManagementGroup`, `Tenant`) |
| `deploymentName` | string | `"Bicep-Deploy-$(System.DefinitionId)-$(Build.BuildId)-$(System.JobAttempt)"` | Name for the deployment |
| `deploymentDescription` | string | `"Deployed by $(Build.DefinitionName) build $(Build.BuildNumber)"` | Description written to Azure deployment history |
| `location` | string | Required* | Azure location for Subscription/Management Group/Tenant scopes |
| `subscriptionId` | string | `""` | Optional subscription ID for `ResourceGroup`/`Subscription` scopes (auto-resolved when omitted) |
| `resourceGroupName` | string | `"rg-my-resource-group"` | Resource group name for ResourceGroup scope |
| `managementGroupId` | string | `"mg-my-management-group"` | Management group ID for ManagementGroup scope |
| `tenantId` | string | `""` | Optional tenant ID for `Tenant` scope (auto-resolved when omitted) |
| `file` | string | Required | Path to the Bicep file to deploy |
| `overrideParameters` | string | `""` | Override parameters for deployment |
| `useLegacyOverrideParameters` | boolean | `true` | Whether to parse `overrideParameters` as legacy `key=value` syntax. Set to `false` to pass native JSON/YAML object string directly to `BicepDeploy@0` |
| `deploymentOutputs` | string | `"Bicep"` | Prefix for output variables (allowed chars: letters, digits, underscore, dot, hyphen) |
| `actionOnUnmanageResources` | string | `""` | Deployment stack only: optional passthrough to `BicepDeploy@0` `actionOnUnmanageResources` |
| `actionOnUnmanageResourceGroups` | string | `""` | Deployment stack only: passthrough to `BicepDeploy@0` `actionOnUnmanageResourceGroups` |
| `actionOnUnmanageManagementGroups` | string | `""` | Deployment stack only: passthrough to `BicepDeploy@0` `actionOnUnmanageManagementGroups` |
| `denySettingsMode` | string | `""` | Deployment stack only: optional passthrough to `BicepDeploy@0` `denySettingsMode` |
| `denySettingsExcludedActions` | string | `""` | Deployment stack only: passthrough to `BicepDeploy@0` `denySettingsExcludedActions` |
| `denySettingsExcludedPrincipals` | string | `""` | Deployment stack only: passthrough to `BicepDeploy@0` `denySettingsExcludedPrincipals` |
| `denySettingsApplyToChildScopes` | boolean | `false` | Deployment stack only: passthrough to `BicepDeploy@0` `denySettingsApplyToChildScopes` |
| `bypassStackOutOfSyncError` | string | `""` | Deployment stack only: optional passthrough to `BicepDeploy@0` `bypassStackOutOfSyncError` (`true`/`false`) |
| `stackTags` | string | `""` | Deployment stack only: passthrough to `BicepDeploy@0` `tags` (JSON/YAML object string) |

*Required for Subscription, Management Group, and Tenant scopes

### Features

- **Native Bicep Task:** Uses Azure DevOps `BicepDeploy@0` for deployments
- **Deployment Stack Support:** Supports `type: deploymentStack` with stack lifecycle controls
- **Multi-Scope Deployment:** Supports all Azure deployment scopes
- **Parameter Processing:** Uses a single `overrideParameters` input with a legacy parsing switch (`useLegacyOverrideParameters`)
- **Scripted Parameter Preparation:** Uses `scripts/ConvertTo-BicepDeploymentParametersJson.ps1` only for legacy `key=value` conversion
- **Output Variables:** Automatically creates Azure DevOps variables from Bicep outputs
- **Native Task Outputs:** Exposes `BicepDeploy@0` output variables (preferred format: `$(bicepDeploy.<outputName>)`)
- **Variable Naming:** Follows structured naming convention: `{deploymentOutputs}.{outputName}.name` and `{deploymentOutputs}.{outputName}.value`
- **Error Handling:** Comprehensive error handling and validation

> **Note:** Legacy mode automatically includes `use-template-files.yml`; no separate setup call is required. With `useLegacyOverrideParameters: false`, deployment remains checkout-free and native `bicepDeploy.*` outputs remain available. Legacy output aliases in native mode require an optional explicit helper call. See [checkout requirements](#use-template-files-template) for repository declarations and consumer source checkout.

For stack-specific input semantics and valid values, refer to the official [`BicepDeploy@0` task documentation](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/bicep-deploy-v0?view=azure-pipelines).

### Parameter Override Examples

```yaml
# Preferred: native JSON object passed directly to BicepDeploy@0
useLegacyOverrideParameters: false
overrideParameters: |
  {
    "environmentName": "$(environmentName)",
    "location": "$(environmentLocation)"
  }

# Also supported: native YAML object passed directly to BicepDeploy@0
useLegacyOverrideParameters: false
overrideParameters: |
  environmentName: "$(environmentName)"
  location: "$(environmentLocation)"

# Simple parameters
useLegacyOverrideParameters: true
overrideParameters: 'environmentName=production resourceGroupName=myRG'

# JSON parameter with escaped quotes
overrideParameters: 'config="{\"database\":{\"name\":\"db\",\"tier\":\"premium\"}}"'

# JSON parameter with backtick escaping
overrideParameters: 'settings={`"logging`":{`"level`":`"info`",`"enabled`":true}}'

# Mixed parameter types
overrideParameters: 'env=prod tags="{\"project\":\"app\",\"team\":\"engineering\"}" debug=false'
```

`overrideParameters` is converted only when `useLegacyOverrideParameters` is `true`. When it is `false`, the value is passed directly to `BicepDeploy@0` and can be either JSON or YAML as documented in [Override parameters](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/bicep-deploy-v0?view=azure-pipelines#override-parameters).

### Output Variables

The template exposes deployment outputs in two formats:
- **Preferred (native `BicepDeploy@0` outputs):** `$(bicepDeploy.<outputName>)` (see [BicepDeploy@0 output usage](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/bicep-deploy-v0?view=azure-pipelines#deployment-outputs))
- **Backward-compatible aliases:** `{deploymentOutputs}.{outputName}.name` and `{deploymentOutputs}.{outputName}.value`, derived from native `BicepDeploy@0` output variables (**deprecated**; scheduled for removal in the next major template version)
- **Consolidated JSON:** Single variable with the `deploymentOutputs` parameter name containing all outputs as JSON

### Usage Examples

For full task syntax and options, see the official [`BicepDeploy@0` task documentation](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/bicep-deploy-v0?view=azure-pipelines).

#### Resource Group Deployment

```yaml
# Check out the source containing infrastructure/main.bicep.
- checkout: self
  path: s

- template: pipelines/lib/bicep-deploy.yml@almguru-templates
  parameters:
    azureSubscription: 'my-azure-connection'
    deploymentScope: 'ResourceGroup'
    resourceGroupName: 'my-resource-group'
    file: 'infrastructure/main.bicep'
    overrideParameters: 'environmentName=production location=eastus'
    deploymentOutputs: 'Infrastructure'

# Use outputs from previous deployment
- script: |
    # Preferred format (native BicepDeploy task outputs)
    echo "Storage Account: $(bicepDeploy.storageAccountName)"
    echo "App Service URL: $(bicepDeploy.appServiceUrl)"

    # Backward-compatible aliases
    echo "Storage Account (legacy): $(Infrastructure.storageAccountName.value)"
    echo "App Service URL (legacy): $(Infrastructure.appServiceUrl.value)"
  displayName: 'Display Deployment Outputs'
```

#### Subscription Scope Deployment

```yaml
- checkout: self
  path: s

- template: pipelines/lib/bicep-deploy.yml@almguru-templates
  parameters:
    azureSubscription: 'my-azure-connection'
    deploymentScope: 'Subscription'
    location: 'eastus'
    file: 'infrastructure/subscription.bicep'
    overrideParameters: 'subscriptionName=Production resourceGroupLocation=eastus'
```

#### Management Group Scope Deployment

```yaml
- checkout: self
  path: s

- template: pipelines/lib/bicep-deploy.yml@almguru-templates
  parameters:
    azureSubscription: 'my-azure-connection'
    deploymentScope: 'ManagementGroup'
    managementGroupId: 'mg-production'
    location: 'eastus'
    file: 'infrastructure/management-group.bicep'
```

#### Deployment Stack Create/Update (Resource Group Scope)

```yaml
- checkout: self
  path: s

- template: pipelines/lib/bicep-deploy.yml@almguru-templates
  parameters:
    azureSubscription: 'my-azure-connection'
    type: 'deploymentStack'
    operation: 'create'
    deploymentScope: 'ResourceGroup'
    resourceGroupName: 'my-resource-group'
    file: 'infrastructure/main.bicep'
    useLegacyOverrideParameters: false
    overrideParameters: |
      environmentName: production
      location: eastus
    actionOnUnmanageResources: 'detach'
    denySettingsMode: 'denyDelete'
    denySettingsExcludedPrincipals: '00000000-0000-0000-0000-000000000000'
    stackTags: |
      Environment: Production
      Owner: PlatformTeam
```

#### Deployment Stack Delete (Resource Group Scope)

```yaml
- checkout: self
  path: s

- template: pipelines/lib/bicep-deploy.yml@almguru-templates
  parameters:
    azureSubscription: 'my-azure-connection'
    type: 'deploymentStack'
    operation: 'delete'
    deploymentScope: 'ResourceGroup'
    resourceGroupName: 'my-resource-group'
    deploymentName: 'production-stack'
    file: 'infrastructure/main.bicep'
    useLegacyOverrideParameters: false
```

## Docker Build Template

**Location:** `pipelines/lib/docker.yml`

Template for building and pushing Docker images to container registries with support for multiple images and custom configurations.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `images` | object | Required | Collection of Docker image configurations |
| `containerRegistry` | string | Required | Container registry service connection |
| `defaultImageTag` | string | `'$(GitVersion_SemVer)'` | Default tag for images |

### Image Object Properties

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `name` | string | Yes | Name of the Docker image |
| `dockerFile` | string | Yes | Path to the Dockerfile |
| `buildContext` | string | Yes | Build context directory |
| `repositoryName` | string | Yes | Repository name in registry |
| `buildArguments` | string | No | Docker build arguments |
| `tag` | string | No | Custom tag (overrides `defaultImageTag`) |

### Usage Example

```yaml
- template: pipelines/lib/docker.yml@almguru-templates
  parameters:
    containerRegistry: 'my-registry-connection'
    defaultImageTag: '$(Build.BuildNumber)'
    images:
    - name: 'api'
      dockerFile: './src/api/Dockerfile'
      buildContext: './src/api'
      repositoryName: 'myproduct'
      buildArguments: '--build-arg VERSION=$(GitVersion_SemVer)'
    - name: 'worker'
      dockerFile: './src/worker/Dockerfile'
      buildContext: './src/worker'
      repositoryName: 'myproduct'
      tag: 'latest'
```

## Run Acceptance Tests Template

**Location:** `pipelines/lib/run-acceptance-tests.yml`

Template for running acceptance tests in Azure DevOps pipelines with support for .NET test assemblies, Pester test scripts, Azure Key Vault integration, and custom test configuration.

For .NET acceptance tests, the template uses the .NET 11 SDK when `runtimeVersion` is omitted. Set `runtimeVersion` to use a different SDK version, and install any older runtimes required by your tests separately.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `azureSubscription` | string | `''` | Azure Resource Manager service connection for test authentication and Key Vault |
| `repositoryResourceName` | string | `'almguru-templates'` | Repository resource for automatic helper setup; use `self` when the helpers are in the pipeline repository |
| `repositoryLocalPath` | string | `''` | Helper checkout path relative to `$(Pipeline.Workspace)`; falls back to `repositoryResourceName` |
| `azureTool` | string | `'auto'` | `auto`: PowerShell for Pester, CLI otherwise; explicit `cli` or `powershell` overrides |
| `azurePowerShellVersion` | string | `'latest'` | Latest installed or exact Az version when the selected tool is PowerShell |
| `environmentName` | string | Required | Target environment name (e.g., Development, Staging, Production) |
| `keyVaultName` | string | `''` | Azure Key Vault name for retrieving secrets |
| `keyVaultValuesFilter` | string | `'*'` | Filter pattern for Key Vault secrets (e.g., 'ConnectionString*') |
| `beforeTestsSteps` | stepList | `[]` | Custom steps to execute before running tests |
| `afterTestsSteps` | stepList | `[]` | Custom steps to execute after running tests |
| `suiteName` | string | `''` | Descriptive name for the test suite |
| `runtimeType` | string | `'none'` | Runtime environment (`none`, `dotnet`, `pester`) |
| `runtimeVersion` | string | `''` | .NET uses `11.x` when omitted; Pester uses latest stable. Specify an override to pin either runtime. |
| `artifactName` | string | `'deploy'` | Directory under `$(Pipeline.Workspace)` containing staged/downloaded tests |
| `files` | string | `'**/*Tests.dll'` | Test-file glob; explicitly use `'**/*.Tests.ps1'` for Pester |
| `arguments` | string | `''` | Additional runner arguments; quote values containing spaces. See Pester options below |
| `environment` | object | `{}` | Environment variables for test execution |

### Features

- **Multi-Runtime Support:** Supports .NET test assemblies and Pester scripts with configurable versions
- **Azure Authentication:** Runtime-aware CLI/PowerShell selection with explicit overrides
- **Azure Key Vault Integration:** Automatically retrieves secrets and configuration
- **Custom Hooks:** Before/after test step hooks for setup/teardown
- **Test Result Publishing:** Automatic TRX (.NET) or NUnit XML (Pester) publishing
- **Environment Variables:** Support for custom environment configuration
- **Automatic Helper Setup:** Includes `use-template-files.yml`; repeated calls reuse the configured path without checking out again. See [checkout requirements](#use-template-files-template).

### Usage Examples

#### Basic .NET Acceptance Tests

```yaml
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    environmentName: 'Development'
    runtimeType: 'dotnet'
    suiteName: 'API Tests'
    files: '**/*AcceptanceTests.dll'
```

#### With Azure Key Vault Integration

```yaml
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    azureSubscription: 'MyAzureConnection'
    environmentName: 'Staging'
    keyVaultName: 'my-keyvault'
    keyVaultValuesFilter: 'ConnectionString*'
    runtimeType: 'dotnet'
    suiteName: 'Integration Tests'
```

#### Pester Acceptance Tests

The agent needs PowerShell 7.2 or newer and access to PowerShell Gallery.
Pester defaults to `latest`, resolving and installing the newest **stable** release
across major versions in CurrentUser scope. Prereleases are excluded. The resolved
version is logged and imported exactly; lookup/install failures do not fall back
to an older installed module. Set `runtimeVersion` to an exact stable Pester
version (5 or newer) for reproducibility. Future major releases may require
template updates.

The runner imports the resolved version even when other versions are installed.
Do not preload a different Pester major in the same execution host: incompatible
Pester assemblies cannot be replaced in-process. Such an import fails explicitly
rather than launching a new process and losing the shared host context.

Stage or download the test scripts and any supporting modules into
`$(Pipeline.Workspace)/<artifactName>` before calling the template. The template
does not download that artifact automatically.

```yaml
# Download/stage your scripts into $(Pipeline.Workspace)/acceptance-tests first.
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    environmentName: 'Development'
    runtimeType: 'pester'
    # Omit runtimeVersion for latest stable, including future major versions.
    runtimeVersion: '6.2.0'
    artifactName: 'acceptance-tests'
    files: '**/*.Tests.ps1'
    suiteName: 'PowerShell API tests'
    arguments: '-TagFilter Smoke,API -ExcludeTagFilter Destructive -Output Detailed'
    environment:
      API_BASE_URL: 'https://api.example.com'
```

Pester options are forwarded through `parameters.arguments` and mapped into
Pester configuration:

| Option | Values |
|--------|--------|
| `-TagFilter` | Include tags; comma-separated or space-separated values, or repeat the option |
| `-ExcludeTagFilter` | Exclude tags; same list syntax as `-TagFilter` |
| `-FullNameFilter` | One or more wildcard full-name filters; quote each name containing spaces |
| `-ExcludePath` | One or more full-path wildcard filters; quote paths containing spaces |
| `-Output` | One of `None`, `Minimal`, `Normal`, `Detailed`, `Diagnostic` |

Filters retain Pester's semantics: tag and full-name inclusion filters are
combined with OR, not AND. Use exclusion filters to remove tests regardless of
which inclusion filter matched.

For example:

```yaml
arguments: >-
  -TagFilter Smoke API
  -FullNameFilter "API acceptance.*" "Database acceptance.*"
  -ExcludePath "**/destructive tests/*"
  -Output Detailed
```

Single or double quotes group literal values; use the other quote style for a
value containing a quote. Arguments are not evaluated as PowerShell code.
Malformed options/quotes, missing values, and unsupported options fail explicitly.
The template controls paths, report configuration, and host lifetime, so Pester
`-Path`, `-Configuration`, `-Container`, `-CI`, and `-PassThru` are not forwarded.
`ALMGURU_TEST_RUNNER_ARGUMENTS` is reserved for internal argument transport.

Each selected file runs separately through `Invoke-TestRunner.ps1`, with a
distinct path-derived `*.pester.xml` NUnit report in a fresh per-invocation
subdirectory of `$(Agent.TempDirectory)`. Both execution and publication use
`$(runtimeResultsDirectory)`, so later suites do not republish earlier reports.
Shared cross-file fixtures are not supported. Files excluded by filters do not
fail a suite that executes other tests; an entirely filtered-out or empty suite succeeds.
Discovery errors and failing tests still fail execution. Reports
are published using the existing `PublishTestResults@2` step even when tests fail.

#### Pester with Authenticated Az PowerShell (Default)

With `azureSubscription`, Pester now defaults to `AzurePowerShell@5`. The task
establishes an Az context, and `Invoke-TestRunner.ps1` calls the Pester adapter
in the **same PowerShell process**. Tests can use Az cmdlets without their own
`Connect-AzAccount` call.

```yaml
# Stage/download scripts into $(Pipeline.Workspace)/acceptance-tests first.
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    azureSubscription: 'MyAzureConnection'
    environmentName: 'Staging'
    runtimeType: 'pester'
    # azureTool: auto is the default; powershell explicitly selects the same tool.
    artifactName: 'acceptance-tests'
    files: '**/*.Tests.ps1'
    arguments: '-TagFilter Azure -Output Detailed'
    environment:
      RESOURCE_GROUP: 'my-test-resource-group'
```

A staged Pester file can use the task-authenticated context directly:

```powershell
Describe 'Azure resources' {
    It 'has an authenticated context' -Tag Azure {
        (Get-AzContext).Subscription.Id | Should -Not -BeNullOrEmpty
    }

    It 'finds the expected resource group' -Tag Azure {
        Get-AzResourceGroup -Name $env:RESOURCE_GROUP | Should -Not -BeNullOrEmpty
    }
}
```

`azurePowerShellVersion` can pin the installed Az version independently of
`runtimeVersion`, which controls Pester or .NET. Pester requires PowerShell 7.2
or newer. Authentication belongs to this task only; before/after hooks remain
separate pipeline steps, not shared sessions. .NET child processes do not
automatically inherit an in-memory Az PowerShell context.

#### Pester with Authenticated Azure CLI (Explicit Override)

**Migration:** Existing Pester tests using `az` must set `azureTool: cli` to
retain their previous authenticated CLI behavior. Azure PowerShell does not
also run `az login`; each invocation selects only one authenticated tool.

```yaml
# Stage/download scripts into $(Pipeline.Workspace)/acceptance-tests first.
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    azureSubscription: 'MyAzureConnection'
    azureTool: 'cli'
    environmentName: 'Staging'
    runtimeType: 'pester'
    artifactName: 'acceptance-tests'
    files: '**/*.Tests.ps1'
    arguments: '-TagFilter Azure -Output Detailed'
    environment:
      RESOURCE_GROUP: 'my-test-resource-group'
```

With `azureTool: cli` and `azureSubscription`, the existing Azure CLI task runs
`Invoke-TestRunner.ps1`, which calls the Pester adapter **in the same PowerShell
process**. Tests inherit the task's environment and Azure CLI configuration and
can call authenticated `az` commands without another login. This does **not**
establish an Az PowerShell `Connect-AzAccount` session. Optional Key Vault retrieval
and before/after hooks retain their existing behavior; hooks are separate
pipeline steps, not shared PowerShell sessions.

For .NET, `azureTool: auto` retains the Azure CLI default. Either runtime can
explicitly select either tool. Without `azureSubscription`, the existing
unauthenticated PowerShell task is used regardless of `azureTool`; no Azure
login is attempted. With `runtimeType: none`, no test execution task is emitted.

#### With Custom Environment Variables and Test Arguments

```yaml
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    environmentName: 'Production'
    runtimeType: 'dotnet'
    suiteName: 'E2E Tests'
    arguments: '--filter Category=Smoke'
    environment:
      API_BASE_URL: 'https://api.myapp.com'
      TEST_TIMEOUT: '300'
```

#### With Custom Setup/Teardown Steps

```yaml
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    environmentName: 'Testing'
    runtimeType: 'dotnet'
    suiteName: 'Database Tests'
    beforeTestsSteps:
      - script: echo "Setting up test database"
        displayName: 'Database Setup'
    afterTestsSteps:
      - script: echo "Cleaning up test data"
        displayName: 'Database Cleanup'
```

## Use Template Files Template

**Location:** `pipelines/lib/use-template-files.yml`

Template for checking out template repository files to make scripts and resources available to other templates in the pipeline.

### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `repositoryResourceName` | string | `'almguru-templates'` | Repository resource name to checkout |
| `repositoryLocalPath` | string | `''` (falls back to `repositoryResourceName`) | Local path for checked out files |

An empty `repositoryLocalPath` means "use `repositoryResourceName`", not an
empty checkout directory. With both defaults, files are checked out to
`$(Pipeline.Workspace)/almguru-templates`. Setting `repositoryResourceName: 'my-templates'`
without overriding the path uses `$(Pipeline.Workspace)/my-templates`;
setting `repositoryLocalPath: 'build-templates'` instead uses
`$(Pipeline.Workspace)/build-templates`. The dependent templates forward these
parameters to this helper and use the same fallback.

### Features

- **Conditional Repository Checkout:** Downloads template resource files only when `almguruTemplateFilesPath` is empty
- **Variable Setup:** Sets `almguruTemplateFilesPath` variable for other templates
- **Resource Management:** Ensures template dependencies are available
- **Per-Job Reuse:** Later calls skip checkout and path setup, preserving the first configured path and generated files

Acceptance tests and legacy-mode Bicep deployments call this helper automatically.
An explicit call is only needed to use helper scripts earlier or configure a custom
path before dependent templates run. The first successful call wins: later arguments
do not replace `almguruTemplateFilesPath`. Do not predefine that variable unless it
points to helper files already available in the current job. Each new job needs its
own setup; files left on a self-hosted agent are not a readiness signal.

The `almguru-templates` repository resource must still be declared (see
[Required Repository Setup](#required-repository-setup)). If using another alias or `self`, pass
`repositoryResourceName` and, when needed, `repositoryLocalPath` to each dependent
template. Use consistent alias/path arguments across calls: all checkout steps
participate in Azure's workspace planning even when skipped at runtime. Runtime
conditions do not bypass repository-resource authorization or declaration checks.

An explicit checkout step, including one nested in these templates, replaces
Azure's implicit `checkout: self`. Add `checkout: self` when your job needs its
own source files. Multi-repository checkout can also change the default source
directory; use `path: s` on the self checkout to keep source files at
`$(Pipeline.Workspace)/s` when tasks use paths relative to that working directory.

### Usage Example

```yaml
# Optional early setup; dependent templates otherwise do this automatically.
- template: pipelines/lib/use-template-files.yml@almguru-templates
  parameters:
    repositoryResourceName: 'almguru-templates'
    repositoryLocalPath: 'build-templates'

# Match alias/path arguments so all expanded checkout steps agree.
- template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
  parameters:
    repositoryResourceName: 'almguru-templates'
    repositoryLocalPath: 'build-templates'
    environmentName: 'Development'
    runtimeType: 'dotnet'
    files: '**/*AcceptanceTests.dll'
```

## Complete Pipeline Examples

### Build and Test Pipeline

```yaml
# azure-pipelines.yml
trigger:
- main

resources:
  repositories:
  - repository: almguru-templates
    type: github
    name: almguru/build-templates
    endpoint: MyGitHubServiceConnection
    ref: main

variables:
  productName: 'myapp'
  resourceGroupName: 'rg-myapp-prod'

stages:
- stage: Build
  displayName: 'Build Stage'
  jobs:        
  - job: BuildDocker
    displayName: 'Build Docker Images'
    steps:
    - template: pipelines/lib/docker.yml@almguru-templates
      parameters:
        containerRegistry: 'registry-connection'
        images:
        - name: 'webapp'
          dockerFile: './Dockerfile'
          buildContext: '.'
          repositoryName: 'myapp'

- stage: Test
  displayName: 'Test Stage'
  dependsOn: Build
  jobs:
  - job: AcceptanceTests
    displayName: 'Run Acceptance Tests'
    steps:
    - template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
      parameters:
        environmentName: 'Testing'
        runtimeType: 'dotnet'
        runtimeVersion: '11.x'
        suiteName: 'Acceptance Tests'
        files: '**/*AcceptanceTests.dll'

- stage: Deploy
  displayName: 'Deploy Stage'
  dependsOn: [Build, Test]
  jobs:
  - job: DeployInfrastructure
    displayName: 'Deploy Infrastructure'
    steps:
    - checkout: self
      path: s

    # Deploy infrastructure using Bicep
    - template: pipelines/lib/bicep-deploy.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-connection'
        deploymentScope: 'ResourceGroup'
        resourceGroupName: '$(resourceGroupName)'
        file: 'infrastructure/main.bicep'
        overrideParameters: 'appName=$(productName) environment=production'
        deploymentOutputs: 'Infrastructure'
    
    # Deploy application using Azure CLI with infrastructure outputs
    - template: pipelines/lib/azure-cli.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-connection'
        script:
          type: 'bash'
          location: 'inlineScript'
          script: |
            # Use outputs from Bicep deployment
            APP_SERVICE_NAME=$(bicepDeploy.appServiceName)
            CONTAINER_REGISTRY=$(bicepDeploy.containerRegistry)
            
            # Deploy container to App Service
            az webapp config container set \
              --name $APP_SERVICE_NAME \
              --resource-group $(resourceGroupName) \
              --docker-custom-image-name $CONTAINER_REGISTRY/myapp/webapp:$(Build.BuildNumber)
          displayName: 'Deploy Application'
```

### Multi-Environment Pipeline with Tests

```yaml
# azure-pipelines.yml
trigger:
- main

resources:
  repositories:
  - repository: almguru-templates
    type: github
    name: almguru/build-templates
    endpoint: MyGitHubServiceConnection
    ref: main

variables:
  productName: 'myapp'

stages:
- stage: Build
  displayName: 'Build'
  jobs:
  - job: Build
    steps:
    - template: pipelines/lib/docker.yml@almguru-templates
      parameters:
        containerRegistry: 'registry-connection'
        images:
        - name: 'api'
          dockerFile: './Dockerfile'
          buildContext: '.'
          repositoryName: '$(productName)'

- stage: DeployDev
  displayName: 'Deploy to Development'
  dependsOn: Build
  jobs:
  - job: Deploy
    steps:
    - checkout: self
      path: s

    - template: pipelines/lib/bicep-deploy.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-dev-connection'
        deploymentScope: 'ResourceGroup'
        resourceGroupName: 'rg-$(productName)-dev'
        file: 'infrastructure/main.bicep'
        overrideParameters: 'appName=$(productName) environment=development'

- stage: TestDev
  displayName: 'Test Development'
  dependsOn: DeployDev
  jobs:
  - job: AcceptanceTests
    steps:
    - template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-dev-connection'
        environmentName: 'Development'
        keyVaultName: 'kv-$(productName)-dev'
        runtimeType: 'dotnet'
        suiteName: 'Development Tests'
        environment:
          API_BASE_URL: 'https://$(productName)-dev.azurewebsites.net'

- stage: DeployProd
  displayName: 'Deploy to Production'
  dependsOn: TestDev
  condition: and(succeeded(), eq(variables['Build.SourceBranch'], 'refs/heads/main'))
  jobs:
  - job: Deploy
    steps:
    - checkout: self
      path: s

    - template: pipelines/lib/bicep-deploy.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-prod-connection'
        deploymentScope: 'ResourceGroup'
        resourceGroupName: 'rg-$(productName)-prod'
        file: 'infrastructure/main.bicep'
        overrideParameters: 'appName=$(productName) environment=production'

- stage: TestProd
  displayName: 'Test Production'
  dependsOn: DeployProd
  jobs:
  - job: SmokeTests
    steps:
    - template: pipelines/lib/run-acceptance-tests.yml@almguru-templates
      parameters:
        azureSubscription: 'azure-prod-connection'
        environmentName: 'Production'
        keyVaultName: 'kv-$(productName)-prod'
        runtimeType: 'dotnet'
        suiteName: 'Production Smoke Tests'
        arguments: '--filter Category=Smoke'
        environment:
          API_BASE_URL: 'https://$(productName).azurewebsites.net'
```
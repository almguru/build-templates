# Azure DevOps Build Templates

Collection of useful templates for Azure DevOps YAML pipelines. This repository provides reusable pipeline templates that standardize common build and deployment tasks in Azure DevOps.

| Description | Status |
|-------------|--------|
| Quality Gate | [![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=almguru_build-templates&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=almguru_build-templates) |
| Bugs | [![Bugs](https://sonarcloud.io/api/project_badges/measure?project=almguru_build-templates&metric=bugs)](https://sonarcloud.io/summary/new_code?id=almguru_build-templates) |
| Code Smells | [![Code Smells](https://sonarcloud.io/api/project_badges/measure?project=almguru_build-templates&metric=code_smells)](https://sonarcloud.io/summary/new_code?id=almguru_build-templates) |
| Maintainability Rating | [![Maintainability Rating](https://sonarcloud.io/api/project_badges/measure?project=almguru_build-templates&metric=sqale_rating)](https://sonarcloud.io/summary/new_code?id=almguru_build-templates) |
| Security Rating | [![Security Rating](https://sonarcloud.io/api/project_badges/measure?project=almguru_build-templates&metric=security_rating)](https://sonarcloud.io/summary/new_code?id=almguru_build-templates) |
| CodeQL | [![CodeQL](https://github.com/almguru/build-templates/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/almguru/build-templates/actions/workflows/github-code-scanning/codeql) |

## Table of Contents

- [Overview](#overview)
- [Available Templates](#available-templates)
- [Quick Start](#quick-start)
- [Documentation](#documentation)
- [Template Testing](#template-testing)
- [Contributing](#contributing)

## Overview

These templates are designed to be reusable across multiple projects and provide standardized patterns for:
- Running Azure CLI commands with different script types
- Running authenticated Az PowerShell scripts through Azure service connections
- Deploying Bicep templates across different Azure scopes
- Building and pushing Docker images
- Running acceptance tests with .NET and Pester support
- Managing template repository resources

## Available Templates

| Template | Purpose | Documentation |
|----------|---------|--------------|
| `build-dotnet.yml` | Build, test, and publish .NET projects | [View Details](pipelines/lib/README.md#build-dotnet-template) |
| `build-powershell.yml` | Lint, test, and package PowerShell scripts and modules | [View Details](pipelines/lib/README.md#build-powershell-template) |
| `azure-cli.yml` | Execute Azure CLI commands | [View Details](pipelines/lib/README.md#azure-cli-template) |
| `azure-powershell.yml` | Execute authenticated Az PowerShell scripts | [View Details](pipelines/lib/README.md#azure-powershell-template) |
| `bicep-deploy.yml` | Deploy Azure Bicep templates | [View Details](pipelines/lib/README.md#bicep-deploy-template) |
| `docker.yml` | Build and push Docker images | [View Details](pipelines/lib/README.md#docker-build-template) |
| `run-acceptance-tests.yml` | Run acceptance tests | [View Details](pipelines/lib/README.md#run-acceptance-tests-template) |
| `run-pester-tests.yml` | Shared Pester execution for build and acceptance pipelines | [View Details](pipelines/lib/README.md#shared-pester-tests-template) |
| `use-template-files.yml` | Checkout template repository once per job; included automatically by dependent templates | [View Details](pipelines/lib/README.md#use-template-files-template) |

## Quick Start

### 1. Required Repository Setup

**⚠️ REQUIRED:** Declare the template repository resource. Examples and automatic helper checkout use the `almguru-templates` alias by default:

```yaml
resources:
  repositories:
  - repository: almguru-templates
    type: github
    name: almguru/build-templates
    endpoint: MyGitHubServiceConnection
    ref: main
```

### 2. Basic Usage Example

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

stages:
- stage: Deploy
  jobs:
  - job: DeployInfrastructure
    steps:
    - checkout: self
      path: s
    - template: pipelines/lib/bicep-deploy.yml@almguru-templates
      parameters:
        azureSubscription: 'my-azure-connection'
        deploymentScope: 'ResourceGroup'
        resourceGroupName: 'my-resource-group'
        file: 'infrastructure/main.bicep'
```

Acceptance tests and legacy-mode Bicep deployments automatically check out helper
files once per job. A separate `use-template-files.yml` call is optional. Include
`checkout: self` when you need your own source files, as in the example above.
For alternate aliases, custom paths, and checkout-free native Bicep mode, see
[template checkout requirements](pipelines/lib/README.md#use-template-files-template).

## Documentation

📖 **[Complete Template Documentation](pipelines/lib/README.md)** - Detailed documentation with parameters, examples, and usage patterns for all templates.

## Template Testing

This repository includes an automated Azure Pipeline (`azure-pipelines.yml`) that tests all templates in the `/pipelines/lib` directory by actually executing them. The pipeline ensures:

- **Template Execution Tests**: Each template is called with various parameter combinations
- **Parameter Validation**: Templates correctly validate and handle parameters
- **Script Execution**: PowerShell scripts used by templates execute without errors
- **Integration Tests**: Template dependencies and cross-references work correctly
- **Accessibility Verification**: All templates are accessible and can be referenced

### Templates Tested

The pipeline actively tests these templates with real execution:

- **azure-cli.yml** - Tested with bash, PowerShell Core, and environment variables; compile-validated with Azure RM and structurally validated for Azure DevOps connection routing
- **azure-powershell.yml** - Task mappings; compile cases for inline/file scripts, environments, and Az versions
- **use-template-files.yml** - Tested with repository checkout operations
- **docker.yml** - Tested with parameter validation scenarios
- **PowerShell scripts** - Tested with various input conditions
- **build-powershell.yml** - PSScriptAnalyzer linting, Pester unit tests through the shared Pester template, and artifact publishing
- **run-acceptance-tests.yml** - Pester execution with latest stable and exact-version overrides, NUnit publishing, filters, and environment injection

Authenticated acceptance tests default to **Az PowerShell for Pester** and
**Azure CLI for .NET**. Set `azureTool: cli` or `azureTool: powershell` to override.
Existing Pester suites using `az` commands must now explicitly set `azureTool: cli`.
The selected task authenticates only its own tool, not both.

**Note**: Bicep deployments and authenticated acceptance-test execution require Azure service connections. Those paths are compile-validated here and exercised in consuming pipelines; the Pester runtime also runs without an Azure connection.

Run the focused Pester runtime checks locally with PowerShell 7.2 or newer:

```powershell
./scripts/Install-PesterRuntime.ps1 -Version latest
./scripts/tests/Invoke-PesterRuntimeTests.ps1
```

The checks cover the shared executor, Pester option forwarding, report isolation,
same-process environment/module context preservation, Azure PowerShell-style
exit-code forwarding, and version selection. No Azure resources are needed;
these checks do not verify live Azure authentication.

The testing pipeline runs automatically on:
- Pull requests to the main branch
- Commits to the main branch
- When templates or scripts are modified

This ensures that all templates execute correctly and are ready for use in production pipelines.

Successful builds from the `main` branch also create and tag a GitHub release by using `$(GitVersion_MajorMinorPatch)` from the `Setup` stage. The pipeline uses GitVersion 7 with GitTools Azure DevOps tasks v5. This repository's test pipeline uses the fixed GitHub service connection name `almguru` for that stage.

## Contributing

We welcome contributions to improve these templates! Please follow our guidelines:

### Branch Naming Convention

This repository follows a structured branch naming convention. All branches must use one of these prefixes:

- `features/` - For new features or enhancements
- `bugfix/` - For bug fixes
- `hotfix/` - For urgent production fixes
- `docs/` - For documentation updates
- `chore/` - For maintenance and cleanup tasks

**Examples:**
- `features/add-docker-template`
- `bugfix/fix-bicep-parameter-parsing`
- `docs/update-readme`

📖 **[Complete Branch Naming Guide](.github/BRANCH_NAMING.md)** - Detailed information about our branch naming conventions.

### How to Contribute

1. Fork the repository
2. Create a feature branch following our naming convention: `git checkout -b features/your-feature-name`
3. Make your changes
4. Test the templates in your pipeline
5. Submit a pull request

Our automated checks will verify that your branch follows the naming convention.

For questions or issues, please create an issue in this repository.

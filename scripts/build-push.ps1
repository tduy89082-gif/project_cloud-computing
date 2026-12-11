param(
    [string]$Profile = "co3141-dev",
    [string]$CredentialProfile = "co3141-ecr",
    [string]$Region = "ap-southeast-1",
    [string]$Repository = "co3141-workload",
    [string]$Tag = "v7"
)

$ErrorActionPreference = "Stop"

# 1. Verify AWS account
$accountId = aws sts get-caller-identity `
    --profile $Profile `
    --query Account `
    --output text

if ($LASTEXITCODE -ne 0 -or !$accountId) {
    throw "AWS identity check failed."
}

if ($accountId -ne "526951022857") {
    throw "Unexpected AWS account: $accountId"
}

# 2. Verify credential profile
$credentialAccount = aws sts get-caller-identity `
    --profile $CredentialProfile `
    --query Account `
    --output text

if ($LASTEXITCODE -ne 0 -or $credentialAccount -ne $accountId) {
    throw "Credential profile does not match deployment account."
}

# 3. Verify Docker ECR Credential Helper
$helper = Get-Command docker-credential-ecr-login -ErrorAction SilentlyContinue

if (!$helper) {
    throw "Amazon ECR Credential Helper not found in PATH."
}

if (!$env:DOCKER_CONFIG) {
    throw "DOCKER_CONFIG is not configured."
}

$configPath = Join-Path $env:DOCKER_CONFIG "config.json"

if (!(Test-Path $configPath)) {
    throw "Docker config.json not found."
}

$config = Get-Content $configPath -Raw | ConvertFrom-Json

$helperEntry = $config.credHelpers.PSObject.Properties |
    Where-Object { $_.Name -eq "$accountId.dkr.ecr.$Region.amazonaws.com" }

if (!$helperEntry -or $helperEntry.Value -ne "ecr-login") {
    throw "ECR Credential Helper is not configured for this registry."
}

# 4. Build image URI
$registry = "$accountId.dkr.ecr.$Region.amazonaws.com"
$repoUri = "$registry/$Repository"

Write-Host "AWS Account: $accountId"
Write-Host "ECR Repository: $repoUri"
Write-Host "Image Tag: $Tag"

# 5. Temporarily use the ECR credential profile for Docker
$oldProfile = $env:AWS_PROFILE
$oldRegion = $env:AWS_DEFAULT_REGION

$env:AWS_PROFILE = $CredentialProfile
$env:AWS_DEFAULT_REGION = $Region
$env:AWS_SDK_LOAD_CONFIG = "true"

$repoRoot = Split-Path $PSScriptRoot -Parent

try {
    Push-Location (Join-Path $repoRoot "workload")

    # Build
    & docker build -t "$Repository`:$Tag" .

    if ($LASTEXITCODE -ne 0) {
        throw "Docker build failed."
    }

    # Tag
    & docker tag "$Repository`:$Tag" "$repoUri`:$Tag"

    if ($LASTEXITCODE -ne 0) {
        throw "Docker tag failed."
    }

    # Push - ECR Credential Helper handles authentication
    & docker push "$repoUri`:$Tag"

    if ($LASTEXITCODE -ne 0) {
        throw "Docker push failed."
    }

    Write-Host "Successfully pushed: $repoUri`:$Tag" -ForegroundColor Green
}
finally {
    Pop-Location

    $env:AWS_PROFILE = $oldProfile
    $env:AWS_DEFAULT_REGION = $oldRegion
}

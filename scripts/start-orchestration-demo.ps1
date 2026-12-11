param(
    [string]$Profile = "co3141-dev",
    [string]$Region = "ap-southeast-1",
    [string]$StackName = "co3141-orchestration",
    [ValidateSet("false", "true")]
    [string]$FailMode = "false",
    [string]$JobId
)

$ErrorActionPreference = "Stop"

# Resolve the Step Functions ARN from the deployed CloudFormation stack.
$stackJson = & aws cloudformation describe-stacks `
    --stack-name $StackName `
    --region $Region `
    --profile $Profile `
    --output json

if ($LASTEXITCODE -ne 0) {
    throw "Could not read CloudFormation stack '$StackName'."
}

$stack = $stackJson | ConvertFrom-Json
$stateMachineArn = ($stack.Stacks[0].Outputs |
    Where-Object { $_.OutputKey -eq "StateMachineArn" }).OutputValue

if ([string]::IsNullOrWhiteSpace($stateMachineArn)) {
    throw "StateMachineArn output was not found in stack '$StackName'."
}

$runId = Get-Date -Format "yyyyMMddHHmmss"
if ([string]::IsNullOrWhiteSpace($JobId)) {
    $JobId = "demo-$runId"
}
$executionName = "demo-$runId"

$executionInput = @{
    jobId = $JobId
    fail  = $FailMode
} | ConvertTo-Json -Compress

# Write JSON to a UTF-8 file without a BOM. This avoids PowerShell quoting
# issues when passing JSON directly to the AWS CLI --input argument.
$inputFile = Join-Path $env:TEMP "co3141-$executionName-input.json"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText($inputFile, $executionInput, $utf8NoBom)

try {
    Write-Host "Starting Step Functions execution..."
    Write-Host "Execution name: $executionName"
    Write-Host "Job ID: $JobId"
    Write-Host "Failure mode: $FailMode"

    & aws stepfunctions start-execution `
        --state-machine-arn $stateMachineArn `
        --name $executionName `
        --input "file://$inputFile" `
        --region $Region `
        --profile $Profile `
        --output json

    if ($LASTEXITCODE -ne 0) {
        throw "Step Functions start-execution failed."
    }
}
finally {
    Remove-Item -LiteralPath $inputFile -Force -ErrorAction SilentlyContinue
}

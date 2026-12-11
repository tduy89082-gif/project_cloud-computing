# CO3141 – Product Demo Guide

Demo the already-deployed system. Use the commands below; do not redeploy or rebuild during the presentation.

## 1. Prepare the environment

Set the AWS profile and Region, then confirm the account:

```powershell
$Profile = "co3141-dev"
$Region = "ap-southeast-1"

aws sts get-caller-identity --profile $Profile
```

Confirm the account is `526951022857`.

Get the current ALB address:

```powershell
$Infra = aws cloudformation describe-stacks `
  --stack-name co3141-shared-infra `
  --region $Region --profile $Profile --output json | ConvertFrom-Json
$AlbDns = ($Infra.Stacks[0].Outputs | Where-Object OutputKey -eq "AlbDnsName").OutputValue
$BaseUrl = "http://$AlbDns"
$BaseUrl
```

Check that the API service is running:

```powershell
aws ecs describe-services --cluster co3141-cluster --services co3141-api-service `
  --region $Region --profile $Profile `
  --query "services[0].{Desired:desiredCount,Running:runningCount,Pending:pendingCount}" --output table
```

If compute was stopped, start one EC2 host and one API task:

```powershell
aws autoscaling update-auto-scaling-group --auto-scaling-group-name co3141-ecs-asg `
  --min-size 1 --desired-capacity 1 --max-size 2 --region $Region --profile $Profile
aws ecs update-service --cluster co3141-cluster --service co3141-api-service `
  --desired-count 1 --region $Region --profile $Profile
```

Wait until the ECS container instance is `ACTIVE`, then check `Running` in the service. If `Desired=1` but `Running=0`, refresh the service deployment with its Capacity Provider strategy:

```powershell
aws ecs update-service --cluster co3141-cluster --service co3141-api-service `
  --desired-count 1 `
  --capacity-provider-strategy capacityProvider=co3141-ec2-capacity,weight=1,base=1 `
  --force-new-deployment --region $Region --profile $Profile
```

Skip startup commands if the API service is already healthy.

## 2. Demo the API

Run the API test:

```powershell
.\scripts\test-api.ps1 -BaseUrl $BaseUrl
```

Show `/health` returning `ok` and `/work` completing successfully.

Send a short concurrent workload (8 requests):

```powershell
.\scripts\load-api.ps1 -BaseUrl $BaseUrl -Workers 4 -RequestsPerWorker 2 -Seconds 2
```

Show the actual success/failure counts. The previously recorded larger test completed **24/24 requests in 21.21 seconds**.

## 3. Show Scheduling evidence

Use the saved results; do not rerun these experiments during the presentation:

- **Spread:** two Worker tasks ran on different EC2 hosts.
- **Binpack:** two Worker tasks ran on the same EC2 host.
- **AWS Batch:** job status `SUCCEEDED`, ExitCode `0`.
- **EventBridge Scheduler:** scheduled Worker task stopped with ExitCode `0`.

## 4. Demo Orchestration

Start one successful job. Keep the Job ID in the current PowerShell session so it can be used to find the DynamoDB record. The helper writes JSON to a temporary UTF-8 file, avoiding PowerShell quoting problems:

```powershell
$RunId = Get-Date -Format yyyyMMddHHmmss
$JobId = "demo-$RunId"
.\scripts\start-orchestration-demo.ps1 -Profile $Profile -Region $Region -JobId $JobId
```

To create a failure-mode execution when needed, use `-FailMode true` and a new Job ID. For the live presentation, use the successful case and show the previously saved duplicate/failure evidence.

In AWS Console, show the Step Functions execution reaching `SUCCEEDED`, then open DynamoDB table `co3141-idempotency` and find the item with `idempotencyKey = $JobId` and `status = SUCCEEDED`.

Duplicate Protection and Permanent Failure were tested previously; show their saved execution evidence instead of launching more jobs.

## 5. Explain scaling accurately

- **ECS Service Auto Scaling** scales application tasks.
- **EC2 Auto Scaling / Capacity Provider** scales EC2 hosts.

The recorded test showed EC2 capacity scaling from 1 to 2 hosts. It did **not** demonstrate the API service scaling beyond 1 task.

## 6. Stop compute after the demo

Run these commands when the environment is no longer needed. Set the ECS scalable target minimum to zero first so target tracking does not keep a minimum API task:

```powershell
aws application-autoscaling update-scalable-target `
  --service-namespace ecs `
  --resource-id service/co3141-cluster/co3141-api-service `
  --scalable-dimension ecs:service:DesiredCount `
  --min-capacity 0 --max-capacity 3 `
  --region $Region --profile $Profile

aws ecs update-service --cluster co3141-cluster --service co3141-api-service `
  --desired-count 0 --region $Region --profile $Profile

aws autoscaling update-auto-scaling-group --auto-scaling-group-name co3141-ecs-asg `
  --min-size 0 --desired-capacity 0 --max-size 2 --region $Region --profile $Profile
```

This stops EC2 compute in the group; retained resources such as the ALB, storage, logs, and public IPv4 addresses may still incur charges.

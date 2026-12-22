# CloudLab AutoStop: Python Lambda that stops idle RDS databases

A small serverless cost-automation project. Every night an **AWS Lambda** function written in **Python (boto3)** finds Amazon RDS databases tagged `AutoStop=true`, stops any that are running, and sends an **email through Amazon SNS** when it does. Everything is built with **Terraform**.

![AutoStop architecture](docs/autostop-architecture.png)

---

## Why I built it

AWS lets you stop an RDS instance for at most **7 days**; after that it **starts it again automatically**. My lab database (`cloud-lab-db`, from [aws-cloud-lab](https://github.com/Abdul-Nayeemop/aws-cloud-lab)) kept coming back on and billing while I wasn't using it. Instead of remembering to stop it every week, this function checks every night and stops it for me.

---

## How it works

| Step | Service | Detail |
|---|---|---|
| 1. Schedule | **EventBridge Scheduler** | `cron(0 23 * * ? *)` in time zone `Asia/Kolkata`: every night at 23:00 |
| 2. Run | **AWS Lambda** | Python 3.13, handler `autostop.lambda_handler`, 128 MB, about 1 second per run |
| 3. Decide | **Amazon RDS** API | Lists every DB instance (with pagination) and applies the rules below |
| 4. Alert | **Amazon SNS** | One email listing the stopped databases; nothing is sent on nights with nothing to stop |
| 5. Record | **CloudWatch Logs** | `/aws/lambda/cloudlab-autostop`, 14-day retention |

**Rules for each database**

1. It must have the tag `AutoStop=true` (opt-in; untagged databases are never touched).
2. Its status must be `available` (already stopped/starting/stopping databases are skipped).
3. If `DRY_RUN=true`, it only logs `DRY RUN: would stop <name>`; otherwise it calls `stop_db_instance`.

Example result (returned by the function and written to the logs):

```json
{"dry_run": false, "stopped": [], "skipped": ["cloud-lab-db (status is stopped)"]}
```

---

## Safety and least privilege

- **Dry-run by default.** `DRY_RUN` defaults to `true` in both the code and Terraform; stopping must be switched on deliberately (`dry_run = "false"` in `terraform.tfvars`).
- **The tag is enforced twice.** The Python code checks it, and the IAM policy only allows `rds:StopDBInstance` when `aws:ResourceTag/AutoStop = true`, so even a bug cannot stop an untagged database.

| Role | Trusted service | Permissions |
|---|---|---|
| `cloudlab-autostop-role` | `lambda.amazonaws.com` | `rds:DescribeDBInstances` · `rds:StopDBInstance` **only on tagged DBs** · `sns:Publish` to its own topic · write to its own log group |
| `cloudlab-autostop-scheduler-role` | `scheduler.amazonaws.com` | `lambda:InvokeFunction` on this one function |

---

## Files

| File | Contents |
|---|---|
| `autostop.py` | The Lambda function. The same file runs locally (`python autostop.py`) thanks to `if __name__ == "__main__":` |
| `list_rds.py` | My first boto3 script: lists RDS instances, status and tags (read-only) |
| `main.tf` | Zip packaging (`archive_file`), log group, IAM roles and policies, Lambda function, EventBridge schedule, SNS topic and email subscription |
| `variables.tf` | `dry_run`, `schedule`, `alert_email`, region and project name |
| `backend.tf` | Remote state in S3 (`cloudlab-autostop/terraform.tfstate`) with encryption and native locking |

---

## Usage

```powershell
# Local test (uses my AWS CLI credentials, dry-run, no emails)
python -m pip install boto3
python autostop.py

# Opt a database in
aws rds add-tags-to-resource --resource-name <db-arn> --tags Key=AutoStop,Value=true

# Deploy (terraform.tfvars holds alert_email and dry_run; it is gitignored)
terraform init
terraform plan        # first deploy: 9 resources
terraform apply       # then confirm the SNS subscription email

# Run it now instead of waiting for 23:00
aws lambda invoke --function-name cloudlab-autostop build\response.json
aws logs tail /aws/lambda/cloudlab-autostop --since 15m
```

---

## What I learned

- **Python and boto3:** clients, dictionaries and lists, paginators, environment variables, and writing a handler that runs both locally and in Lambda.
- **Lambda:** handler naming (`file.function`), packaging code as a zip with `source_code_hash` so changes redeploy, cold starts (`Init Duration`), and reading the `REPORT` line for duration and memory.
- **EventBridge Scheduler:** AWS 6-field cron, why one of day-of-month/day-of-week must be `?`, and time-zone-aware schedules.
- **Trust policy vs permissions policy:** I accidentally put a statement with `Resource` into the scheduler's trust policy and AWS rejected it (`MalformedPolicyDocument: Has prohibited field Resource`). Trust policies say **who** can assume a role; permissions policies say **what** it can do.
- **Indentation is logic in Python:** a variable read accidentally placed inside the dry-run branch would have crashed the alert step only when a database was really stopped. Tests passed because `stopped and SNS_TOPIC_ARN` short-circuits on an empty list. I fixed it by moving the setting to module level.

---

## Cost

Lambda (about 30 runs a month, ~1 second each), EventBridge Scheduler, SNS email and a few KB of logs are all within the AWS free tier: **about $0 per month**, compared with an RDS instance left running by mistake.

---

## Related repositories

| Repository | Contents |
|---|---|
| [aws-cloud-lab](https://github.com/Abdul-Nayeemop/aws-cloud-lab) | The 3-tier app (console build), Dockerfile and GitHub Actions CI/CD |
| [cloudlab-terraform](https://github.com/Abdul-Nayeemop/cloudlab-terraform) | The EC2 + Auto Scaling version in Terraform |
| [cloudlab-ecs](https://github.com/Abdul-Nayeemop/cloudlab-ecs) | The containerized version on ECS Fargate |
| [cloudlab-cicd](https://github.com/Abdul-Nayeemop/cloudlab-cicd) | GitHub Actions → AWS via OIDC |

---

**Author:** Abdul Nayeem · AWS Certified Solutions Architect – Associate · [LinkedIn](https://linkedin.com/in/abdul-nayeem-240a452a6)

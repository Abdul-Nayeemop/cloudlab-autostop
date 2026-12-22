import os
import boto3

REGION = os.environ.get("AWS_REGION", "ap-southeast-2")
TAG_KEY = "AutoStop"
DRY_RUN = os.environ.get("DRY_RUN", "true").lower() == "true"

rds = boto3.client("rds", region_name=REGION)
sns = boto3.client("sns", region_name=REGION)


def get_tags(db):
    """Turn AWS's tag list into a simple dict: {"Key": "Value"}."""
    return {t["Key"]: t["Value"] for t in db.get("TagList", [])}


def lambda_handler(event, context):
    stopped = []
    skipped = []

    paginator = rds.get_paginator("describe_db_instances")
    for page in paginator.paginate():
        for db in page["DBInstances"]:
            name = db["DBInstanceIdentifier"]
            status = db["DBInstanceStatus"]
            tags = get_tags(db)

            if tags.get(TAG_KEY, "").lower() != "true":
                skipped.append(f"{name} (no {TAG_KEY}=true tag)")
                continue

            if status != "available":
                skipped.append(f"{name} (status is {status})")
                continue

            if DRY_RUN:
                print(f"DRY RUN: would stop {name}")
                SNS_TOPIC_ARN = os.environ.get("SNS_TOPIC_ARN", "")
            else:
                rds.stop_db_instance(DBInstanceIdentifier=name)
                print(f"Stopping {name}")
            stopped.append(name)

        result = {"dry_run": DRY_RUN, "stopped": stopped, "skipped": skipped}
    print(result)

    if stopped and SNS_TOPIC_ARN:
        prefix = "[DRY RUN] Would stop" if DRY_RUN else "Stopped"
        sns.publish(
            TopicArn=SNS_TOPIC_ARN,
            Subject=f"{prefix} {len(stopped)} RDS database(s)",
            Message=f"{prefix}: {', '.join(stopped)}\n\nSkipped: {', '.join(skipped) or 'none'}",
        )
        print("Alert sent")
    return result


if __name__ == "__main__":
    lambda_handler({}, None)
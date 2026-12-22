import boto3

rds = boto3.client("rds", region_name="ap-southeast-2")

response = rds.describe_db_instances()

for db in response["DBInstances"]:
    name = db["DBInstanceIdentifier"]
    status = db["DBInstanceStatus"]
    tags = {t["Key"]: t["Value"] for t in db.get("TagList", [])}
    print(f"{name}: status={status}, tags={tags}")
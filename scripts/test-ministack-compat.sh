#!/usr/bin/env bash
set -euo pipefail
umask 077
work=$(mktemp -d "$HOME/devops-lab-terraform-compat.XXXXXXXX")
echo "work=$work"
exec > >(tee "$work/compat.log") 2>&1
image=ministackorg/ministack@sha256:e4df975ccacaf75363b297cc0aad5770752f99857160b5d4a1a97f8d1554f443
name=terraform-compat-${work##*.}
port=14569
endpoint="http://127.0.0.1:$port"
docker run --pull=never -d --name "$name" --memory=512m --cpus=1 -p "127.0.0.1:$port:4566" "$image"
trap 'docker stop -t 30 "$name"' EXIT
aws_local(){
 env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/nonexistent AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_EC2_METADATA_DISABLED=true AWS_MAX_ATTEMPTS=1 NO_PROXY=127.0.0.1 aws --no-cli-pager --cli-connect-timeout 2 --cli-read-timeout 5 --region us-east-1 --endpoint-url "$endpoint" "$@"
}
for attempt in {1..20}; do
 if aws_local s3api list-buckets >/dev/null 2>&1; then break; fi
 sleep 1
done
s=compat-modular-s3
aws_local s3api create-bucket --bucket "$s"
aws_local s3api put-bucket-tagging --bucket "$s" --tagging '{"TagSet":[{"Key":"Environment","Value":"dev"}]}'
aws_local s3api head-bucket --bucket "$s"
test "$(aws_local s3api get-bucket-tagging --bucket "$s" --query 'TagSet[?Key==`Environment`].Value | [0]' --output text)" = dev
for status in Enabled Suspended; do
 aws_local s3api put-bucket-versioning --bucket "$s" --versioning-configuration "Status=$status"
 test "$(aws_local s3api get-bucket-versioning --bucket "$s" --query Status --output text)" = "$status"
done
echo 'S3 PASS: create, head, tags, Enabled and Suspended'
r=compat-modular-role
aws_local iam create-role --role-name "$r" --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"sts:AssumeRole","Principal":{"Service":"ec2.amazonaws.com"}}]}' --tags Key=Environment,Value=dev
test "$(aws_local iam get-role --role-name "$r" --query Role.RoleName --output text)" = "$r"
test "$(aws_local iam list-role-tags --role-name "$r" --query 'Tags[?Key==`Environment`].Value | [0]' --output text)" = dev
aws_local iam list-attached-role-policies --role-name "$r"
aws_local iam list-role-policies --role-name "$r"
echo 'IAM PASS: create, read, tags, policy listings'
q=compat-modular-queue
queue=$(aws_local sqs create-queue --queue-name "$q" --attributes VisibilityTimeout=30,MessageRetentionPeriod=345600 --tags Environment=dev --query QueueUrl --output text)
case "$queue" in http://*) ;; *) echo 'Unexpected queue URL'; exit 1;; esac
queue_path=${queue#http://}
case "$queue_path" in */"$q") ;; *) exit 1;; esac
queue_url="$endpoint/${queue_path#*/}"
echo "returned_queue_url=$queue tested_queue_url=$queue_url"
test "$(aws_local sqs get-queue-attributes --queue-url "$queue_url" --attribute-names VisibilityTimeout --query Attributes.VisibilityTimeout --output text)" = 30
test "$(aws_local sqs get-queue-attributes --queue-url "$queue_url" --attribute-names MessageRetentionPeriod --query Attributes.MessageRetentionPeriod --output text)" = 345600
test "$(aws_local sqs list-queue-tags --queue-url "$queue_url" --query Tags.Environment --output text)" = dev
aws_local sqs send-message --queue-url "$queue_url" --message-body modular-smoke
test "$(aws_local sqs receive-message --queue-url "$queue_url" --wait-time-seconds 2 --query 'Messages[0].Body' --output text)" = modular-smoke
echo 'SQS PASS: create, attributes, tags, send and receive'
d=compat-modular-table
aws_local dynamodb create-table --table-name "$d" --attribute-definitions AttributeName=report_id,AttributeType=S --key-schema AttributeName=report_id,KeyType=HASH --billing-mode PAY_PER_REQUEST --tags Key=Environment,Value=dev
test "$(aws_local dynamodb describe-table --table-name "$d" --query Table.TableStatus --output text)" = ACTIVE
test "$(aws_local dynamodb describe-table --table-name "$d" --query 'Table.KeySchema[0].AttributeName' --output text)" = report_id
arn=$(aws_local dynamodb describe-table --table-name "$d" --query Table.TableArn --output text)
test "$(aws_local dynamodb list-tags-of-resource --resource-arn "$arn" --query 'Tags[?Key==`Environment`].Value | [0]' --output text)" = dev
aws_local dynamodb put-item --table-name "$d" --item '{"report_id":{"S":"smoke"},"status":{"S":"ok"}}'
test "$(aws_local dynamodb get-item --table-name "$d" --key '{"report_id":{"S":"smoke"}}' --consistent-read --query Item.status.S --output text)" = ok
echo 'DynamoDB PASS: create PAY_PER_REQUEST, describe, tags, put and get'

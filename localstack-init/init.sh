#!/usr/bin/env bash
set -euo pipefail

ENDPOINT="http://localhost:4566"
AWS_REGION="ap-northeast-1"
AWS_ACCESS_KEY_ID="test"
AWS_SECRET_ACCESS_KEY="test"
QUEUE_NAME="SQS_ALERT_QUEUE"
SNS_TOPIC_NAME="stg-maira-sns-topic"

export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_ACCESS_KEY_ID
export AWS_SECRET_ACCESS_KEY

for i in $(seq 1 60); do
  if curl -sS "$ENDPOINT/_localstack/health" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

aws --endpoint-url="$ENDPOINT" sqs create-queue --queue-name "$QUEUE_NAME" || true

QUEUE_URL="$ENDPOINT/000000000000/$QUEUE_NAME"

QUEUE_ARN=$(aws --endpoint-url="$ENDPOINT" sqs get-queue-attributes \
  --queue-url "$QUEUE_URL" \
  --attribute-names QueueArn \
  --query "Attributes.QueueArn" \
  --output text || true)

TOPIC_ARN=$(aws --endpoint-url="$ENDPOINT" sns create-topic --name "$SNS_TOPIC_NAME" --output text || true)
if [ -z "${TOPIC_ARN:-}" ] || [ "$TOPIC_ARN" = "None" ]; then
  TOPIC_ARN=$(aws --endpoint-url="$ENDPOINT" sns list-topics --query "Topics[?contains(TopicArn, '${SNS_TOPIC_NAME}')].TopicArn | [0]" --output text || true)
fi

if [ -n "${QUEUE_ARN:-}" ] && [ -n "${TOPIC_ARN:-}" ] && [ "$QUEUE_ARN" != "None" ] && [ "$TOPIC_ARN" != "None" ]; then
  POLICY_JSON=$(jq -n --arg qarn "$QUEUE_ARN" --arg tarn "$TOPIC_ARN" '{
    "Version": "2012-10-17",
    "Id": ($qarn + "/SQSDefaultPolicy"),
    "Statement": [
      {
        "Sid": "Allow-SNS-SendMessage",
        "Effect": "Allow",
        "Principal": "*",
        "Action": "SQS:SendMessage",
        "Resource": $qarn,
        "Condition": { "ArnEquals": { "aws:SourceArn": $tarn } }
      }
    ]
  }')

  ATTR_FILE=$(mktemp)
  jq -n --arg policy "$POLICY_JSON" '{Policy:$policy}' > "$ATTR_FILE"

  aws --endpoint-url="$ENDPOINT" sqs set-queue-attributes \
    --queue-url "$QUEUE_URL" \
    --attributes "file://$ATTR_FILE" || true

  aws --endpoint-url="$ENDPOINT" sns subscribe \
    --topic-arn "$TOPIC_ARN" \
    --protocol sqs \
    --notification-endpoint "$QUEUE_ARN" \
    --attributes RawMessageDelivery=true \
    --output text || true

  rm -f "$ATTR_FILE"
fi

echo "SQS Queue URL: $QUEUE_URL"
echo "SQS Queue ARN: $QUEUE_ARN"
echo "SNS Topic ARN: $TOPIC_ARN"

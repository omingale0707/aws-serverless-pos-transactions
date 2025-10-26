import boto3
import gzip
import json
import os
from datetime import datetime
import logging
import ast

logger = logging.getLogger()
logger.setLevel(logging.INFO)
s3 = boto3.client('s3')
S3_BUCKET = os.environ['S3_BUCKET']

def lambda_handler(event, context):
    for record in event['Records']:
        # SQS message body is the gzipped data (as bytes, not base64)
        logger.info(f"Processing SQS message ID: {record['body']}")
        sns_message = json.loads(record['body'])  # SQS delivers as string, so encode back to bytes

        try:
            gzipped_bytes = ast.literal_eval(sns_message.get('Message'))
            txn_id = sns_message['MessageAttributes']['txn_id']['Value']
            store_id = sns_message['MessageAttributes']['store_id']['Value']
            s3_key = f"transactions/{txn_id}_{store_id}.json.gz"
        except Exception as e:
            print(f"Error decompressing or parsing SQS message: {e}")
            continue

        # Write gzipped data to S3
        try:
            s3.put_object(
                Bucket=S3_BUCKET,
                Key=s3_key,
                Body=gzipped_bytes,
                ContentType='application/gzip'
            )
            print(f"Wrote transaction {txn_id} to S3: {s3_key}")
        except Exception as e:
            print(f"Error writing to S3: {e}")

    return {'statusCode': 200}
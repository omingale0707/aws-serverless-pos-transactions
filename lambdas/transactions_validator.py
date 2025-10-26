import json
import gzip
import boto3
import os
import base64
import logging
from datetime import datetime as dt

# logging.basicConfig(level=logging.INFO)
logger = logging.getLogger()
logger.setLevel(logging.INFO)
sns = boto3.client('sns')
VALID_SNS_TOPIC_ARN = os.environ['SNS_TOPIC_ARN']
INVALID_SNS_TOPIC_ARN = os.environ['INVALID_SNS_TOPIC_ARN']

def lambda_handler(event, context):
    batch_item_failures = []
    logger.info(f"Received {len(event['Records'])} records")

    for record in event['Records']:
        # Kinesis data is base64 encoded
        payload = record['kinesis']['data']
        logger.info(f"Processing record: {record['kinesis']['sequenceNumber']} with partition key: {record['kinesis']['partitionKey']}")
        gzipped_bytes = base64.b64decode(payload)

        try:
            decompressed = gzip.decompress(gzipped_bytes)
            logger.debug(f"Decompressed record: {decompressed.decode('utf-8')}...")  
            txn = json.loads(decompressed.decode('utf-8'))
        except Exception as e:
            print(f"Error decompressing or parsing record: {e}")
            batch_item_failures.append({'itemIdentifier': record['kinesis']['sequenceNumber']})
            continue
        
        kinesis_ts = record['kinesis'].get('approximateArrivalTimestamp')

        if kinesis_ts:
            kinesis_arrival_ts = dt.fromtimestamp(kinesis_ts).strftime("%Y-%m-%d %H:%M:%S.%f")[:-3]
        else:
            kinesis_arrival_ts = "N/A"

        attributes = {
            'kinesis_arrival_timestamp': {
                'DataType': 'String',
                'StringValue': kinesis_arrival_ts,
            },
            'store_id': {
                'DataType': 'String',
                'StringValue': record['kinesis']['partitionKey'],
            },
            'txn_id': {
                'DataType': 'String',
                'StringValue': txn['transaction_id'],
            }
        }


        logger.debug(attributes)

        # Simple validation rule
        # Validation: total must be >= 0
        if txn.get('total', 0) >= 0:
            
            # Publish to valid SNS topic
            try:
                sns.publish(
                    TopicArn=VALID_SNS_TOPIC_ARN,
                    Message=str(gzipped_bytes),
                    MessageAttributes=attributes
                )
                logger.info(f"Published valid transaction {txn.get('transaction_id')}")
            except Exception as e:
                logger.error(f"Error publishing valid transaction {txn.get('transaction_id')}: {e}")
                batch_item_failures.append({'itemIdentifier': record['kinesis']['sequenceNumber']})
        else:
            # Publish to invalid SNS topic
            try:
                sns.publish(
                    TopicArn=INVALID_SNS_TOPIC_ARN,
                    Message=str(gzipped_bytes),
                    MessageAttributes=attributes
                )
                logger.info(f"Published invalid transaction {txn.get('transaction_id')}")
            except Exception as e:
                logger.error(f"Error publishing invalid transaction {txn.get('transaction_id')}: {e}")
                batch_item_failures.append({'itemIdentifier': record['kinesis']['sequenceNumber']})

    return {
        'statusCode': 200,
        'batchItemFailures': batch_item_failures
    }




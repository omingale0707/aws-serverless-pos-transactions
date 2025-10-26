import gzip
import json
import ast
import pg8000
import logging
import os

logger = logging.getLogger()
logger.setLevel(logging.INFO)

def get_db_connection():
    return pg8000.connect(
        host=os.environ['DB_HOST'],
        port=int(os.environ.get('DB_PORT', 5432)),
        database=os.environ['DB_NAME'],
        user=os.environ['DB_USER'],
        password=os.environ['DB_PASSWORD'],
        ssl_context=True
    )

def lambda_handler(event, context):
    conn = None
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        for record in event['Records']:
            logger.info(f"Processing SQS message: {record['body']}")
            sns_message = json.loads(record['body'])
            try:
                gzipped_bytes = ast.literal_eval(sns_message.get('Message'))
                decompressed = gzip.decompress(gzipped_bytes)
                kinesis_arrival_timestamp = sns_message['MessageAttributes']['kinesis_arrival_timestamp']['Value']
                txn = json.loads(decompressed.decode('utf-8'))
            except Exception as e:
                logger.error(f"Error decompressing or parsing SQS message: {e}")
                continue

            try:
                cursor.execute(
                    """
                    INSERT INTO pos.transactions (
                        transaction_id, timestamp, store_id, store_name,
                        cashier_id, cashier_name, num_items, total, kinesis_arrival_timestamp, created_on_dt
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, NOW())
                    """,
                    (
                        txn.get('transaction_id'),
                        txn.get('timestamp'),
                        txn.get('store_id'),
                        txn.get('store_name'),
                        txn.get('cashier_id'),
                        txn.get('cashier_name'),
                        txn.get('num_items'),
                        txn.get('total'),
                        kinesis_arrival_timestamp
                    )
                )
                logger.info(f"Inserted transaction {txn.get('transaction_id')} into RDS")
            except Exception as e:
                logger.error(f"Error inserting transaction into RDS: {e}")
                continue

        conn.commit()
    except Exception as e:
        logger.error(f"Database connection or commit error: {e}")
    finally:
        if conn:
            conn.close()
    return {'statusCode': 200}

# if __name__ == "__main__":
#     # For local testing
#     sns_message = r"""{
#     "Type" : "Notification",
#     "MessageId" : "5f3c5eac-17de-55c2-b3ec-3ff6d537a341",
#     "TopicArn" : "arn:aws:sns:ap-south-1:545009832201:valid-txns",
#     "Message" : "b'\\x1f\\x8b\\x08\\x00\\xaa\\xc0\\xe0h\\x02\\xffeRmK\\xc30\\x18\\xfc+\\xa5_\\xb5%om\\xcd>\\xa90\\x84\\xd1\\xe9\\xd0\"\\x8a\\xc8\\x88\\xf5\\xc1\\x855\\xc9\\x96\\xa6\\xe8\\x1c\\xfb\\xef&\\xa5\\x9b\\x15\\xbf%w\\x97\\xbb\\xcb\\x93\\xeccg\\x85nE\\xed\\xa4\\xd1K\\xf9\\x1eO\\xa2\\xb8z\\xbae\\x183\\x8e0\\x8b\\xcf\\xa3\\xd8I\\x05\\xad\\x13j\\x138\\x82H\\x96`\\x94 \\x16a2A\\xc5\\x84\\x90\\x94d\\xe8\\x02\\xe7A\\xda:capy\\xa8\\xee\\xee\\xa7\\x08\\x91_\\\\\\x0b\\x05\\x81Y\\x18\\xeb\\xc0&\\x95\\xf9\\xd4-\\xe8\\xf7\\xe8\\x11>D\\xbb\\x92\\x16\\x82\\xb4\\x0eK\\xb0\\x83\\xc9t\\xbe@\\x83\\xc7\\x918\\xba\\\\i\\r\\xd1b%\\x9bFn\\xda^\\xd0\\xf9\\x18\\x05\\xd6\\x93\\xfb\\xd3f\\xf0)\\xef\\x9e\\xaf\\xca\\x1c\\x15YN\\xc7\\xd2\\xb1\\x99\\x88\\xe6\\xbe\\x8c\\xf9\\x16A\\x00J\\xc8&\\x10\\xdbZ\\x84\\xb2\\x97\\xf0\\xe5\\x07\\xd0@Z\\x1b\\x15\\xf8\\xcd\\xca\\xe8\\xfe\\xe0\\x19N\\xf2\\x8c\\'9\\xcf\\x12\\xc6\\x0b\\xfa\\xc50\\xef\\x13\\x1a\\xb3\\x13\\x8d\\xdb-\\x15\\xa8\\xb7\\xbe\\x92\\xb3\\x1d\\x1c<\\xa1;\\xb5\\x94\\x0eT\\xeb1\\xe2\\xf7\\xc7\\xf5\\xcb>n\\xd7]\\xb0\\x9cMi~s\\xcf\\x10\\xc7\\xc1\\xe8\\xd8p\\x06\\xfe\\x99\\xfaY\\xca\\xef\\x1e\\xa0\\xfd\\xc4k\\xd3\\x98`\\x1f\\xdfX\\xd8\\x05\\xa0\\xd3\\xd2-7V\\xd6A\\x94\\xb3\\xb4(<\\xb8\\xed\\x84v\\xd2\\xed\\x86Lg\\x9c\\x08\\xb7\\xc3\\x84\\xa7\\x19\\xf3\\xadN\\xd9UR^\\x97\\x9c\\x92|\\x1c]%\\x0f\\xfeu\\xdc8\\xbc\\xfc\\x93}\\xdd\\x88z\\xfd/\\x9c\\xb0\\x94\\xd1\\xbf\\xe1t\\x14^\\xd0\\x94\\xf0\\xc3\\xeb\\x08\\xf1\\x7f+\\xbd\\xa0\\x87\\x1f\\xbdS6 \\x93\\x02\\x00\\x00'",
#     "Timestamp" : "2025-10-04T06:37:29.108Z",
#     "SignatureVersion" : "1",
#     "Signature" : "I/Ks6iPleM+tvpbYTpSrW8hx/fs/1Ek+fK+3dJExqKBYK+eAuKMddE/PvepOglB5GhZuEABzOlfu+2Jr8tyTSJt/D4gFS8EphTWYHFqtPP//qkMI0Ls67QRBVqH4xmDvEJq/wpSbiWCu/Srn0yGvXyzau3/fX8jj3J9a8HZvzlAjue8Bbgtbl+p37qeC9Zr36Em7LH9o9DLl+ARb8zeHVm/e3i3QV4f65xNfL284kkUhDG+sFoPNGIxfZ3rpqFaJU1AhhWy7PPiuGZwAvl5j9qQitSHVZg+fuTqhsthYkEqA8+Zn7ux86uJmjF2DjgGhiameGaXl+N1R29EBkZlCyA==",
#     "SigningCertURL" : "https://sns.ap-south-1.amazonaws.com/SimpleNotificationService-6209c161c6221fdf56ec1eb5c821d112.pem",
#     "UnsubscribeURL" : "https://sns.ap-south-1.amazonaws.com/?Action=Unsubscribe&SubscriptionArn=arn:aws:sns:ap-south-1:545009832201:valid-txns:0b851296-12f9-4148-bc15-85f63f570faa",
#     "MessageAttributes" : {
#         "store_id" : {"Type":"String","Value":"STORE002"},
#         "txn_id" : {"Type":"String","Value":"TXN41149014"},
#         "kinesis_arrival_timestamp" : {"Type":"String","Value":"2025-10-04 06:37:28.862"}
#     }
#     }"""

#     msg = json.loads(sns_message)
#     print(gzip.decompress(ast.literal_eval(msg.get('Message'))).decode('utf-8'))
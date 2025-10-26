output "jump_box_public_ip" {
  description = "Public IP of the jump box EC2 instance"
  value       = aws_instance.jump_box.public_ip
}

output "private_subnet_a_id" {
  description = "ID of private subnet A"
  value       = aws_subnet.private_a.id
}

output "private_subnet_b_id" {
  description = "ID of private subnet B"
  value       = aws_subnet.private_b.id
}

output "rds_endpoint" {
  description = "RDS endpoint"
  value       = aws_db_instance.pos_rds.endpoint
}

output "rds_db_name" {
  description = "RDS database name"
  value       = aws_db_instance.pos_rds.db_name
}

output "rds_username" {
  description = "RDS database username"
  value       = aws_db_instance.pos_rds.username
}

output "s3_bucket_name" {
  description = "S3 bucket name for transactions"
  value       = aws_s3_bucket.txns_bucket.bucket
}

output "validator_lambda_name" {
  description = "Validator Lambda function name"
  value       = aws_lambda_function.validator_lambda.function_name
}

output "s3_saver_lambda_name" {
  description = "S3 Saver Lambda function name"
  value       = aws_lambda_function.s3_saver_lambda.function_name
}

output "rds_loader_lambda_name" {
  description = "RDS Loader Lambda function name"
  value       = aws_lambda_function.rds_loader_lambda.function_name
}

output "kinesis_stream_name" {
  description = "Kinesis stream name"
  value       = aws_kinesis_stream.pos_stream.name
}

output "valid_sns_topic_arn" {
  description = "Valid transactions SNS topic ARN"
  value       = aws_sns_topic.valid_topic.arn
}

output "invalid_sns_topic_arn" {
  description = "Invalid transactions SNS topic ARN"
  value       = aws_sns_topic.invalid_topic.arn
}

output "pos_s3_queue_url" {
  description = "SQS queue URL for S3 saver lambda"
  value       = aws_sqs_queue.pos_s3_queue.url
}

output "pos_postgres_queue_url" {
  description = "SQS queue URL for RDS loader lambda"
  value       = aws_sqs_queue.pos_postgres_queue.url
}
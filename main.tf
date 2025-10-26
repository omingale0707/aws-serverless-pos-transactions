resource "aws_subnet" "private_a" {
  vpc_id                  = var.vpc_id
  cidr_block              = var.cidr_block_1
  availability_zone       = var.az1
  map_public_ip_on_launch = false

  tags = {
    Name        = "private-subnet-1a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id                  = var.vpc_id
  cidr_block              = var.cidr_block_2 
  availability_zone       = var.az2
  map_public_ip_on_launch = false

  tags = {
    Name        = "private-subnet-1b"
  }
}

# Route table for private subnets
resource "aws_route_table" "private_subnet_rt" {
  vpc_id = var.vpc_id

  route = []

  tags = {
    Name = "private-subnet-rt"
  }
}

resource "aws_route_table_association" "a" {
  subnet_id      = aws_subnet.private_a.id
  route_table_id = aws_route_table.private_subnet_rt.id
}

resource "aws_route_table_association" "b" {
  subnet_id      = aws_subnet.private_b.id
  route_table_id = aws_route_table.private_subnet_rt.id
}

resource "aws_security_group" "jump_box_sg" {
  name        = "jump-box-sg"
  description = "Security group for jump box EC2 instance for connecting to RDS"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "allow_ssh_ipv4" {
  security_group_id = aws_security_group.jump_box_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 22
  ip_protocol       = "tcp"
  to_port           = 22
}

resource "aws_vpc_security_group_egress_rule" "allow_all_traffic_ipv4" {
  security_group_id = aws_security_group.jump_box_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "rds_sg" {
  name        = "private-subnet-rds-sg"
  description = "Security group for private RDS instance"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "allow_jump_box_to_rds" {
  security_group_id = aws_security_group.rds_sg.id
  referenced_security_group_id = aws_security_group.jump_box_sg.id
  from_port         = 5432
  ip_protocol       = "tcp"
  to_port           = 5432
}

resource "aws_vpc_security_group_ingress_rule" "allow_loader_lambda_to_rds" {
  security_group_id = aws_security_group.rds_sg.id
  referenced_security_group_id = aws_security_group.rds_loader_lambda_sg.id
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "allow_rds_sg_all_ipv4_traffic" {
  security_group_id = aws_security_group.rds_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

data "aws_ami" "amazon_linux_latest" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

data "aws_subnet" "selected" {
  availability_zone = var.az1
  vpc_id = var.vpc_id
  default_for_az = true
}

resource "aws_instance" "jump_box" {
  ami                         = data.aws_ami.amazon_linux_latest.id
  instance_type               = "t2.micro"
  subnet_id                   = data.aws_subnet.selected.id
  vpc_security_group_ids      = [aws_security_group.jump_box_sg.id]
  associate_public_ip_address = true
  availability_zone = var.az1
  force_destroy = true
  monitoring = false
  key_name = var.key_name

  tags = {
    Name    = "jump-box"
  }
}

# Kinesis Stream
resource "aws_kinesis_stream" "pos_stream" {
  name             = "pos-transactions-stream"
  shard_count      = 1
  retention_period = 24
  stream_mode_details {
    stream_mode = "PROVISIONED"
  }
}

# Valid transactions SNS topic
resource "aws_sns_topic" "valid_topic" {
  name = "valid-transactions-topic" 
}

# Invalid transactions SNS topic
resource "aws_sns_topic" "invalid_topic" {
  name = "invalid-transactions-topic"
}

# SQS Queue for S3 saver lambda
resource "aws_sqs_queue" "pos_s3_queue" {
  name                      = "s3-transactions-queue"
  visibility_timeout_seconds = 120
  message_retention_seconds = 3600
}

# SQS Subscription to SNS
resource "aws_sns_topic_subscription" "pos_sqs_sub" {
  topic_arn = aws_sns_topic.valid_topic.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.pos_s3_queue.arn
}

# Allow SNS to send messages to SQS
resource "aws_sqs_queue_policy" "sns_to_sqs" {
  queue_url = aws_sqs_queue.pos_s3_queue.url
  policy    = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": "*",
    "Action": "SQS:SendMessage",
    "Resource": "${aws_sqs_queue.pos_s3_queue.arn}",
    "Condition": {
      "ArnEquals": {"aws:SourceArn": "${aws_sns_topic.valid_topic.arn}"}
    }
  }]
}
EOF
}

# SQS Queue for rds loader lambda
resource "aws_sqs_queue" "pos_postgres_queue" {
  name                      = "rds-transactions-queue"
  visibility_timeout_seconds = 120
  message_retention_seconds = 3600
}

# SQS Subscription to SNS
resource "aws_sns_topic_subscription" "pos_sqs_rds_sub" {
  topic_arn = aws_sns_topic.valid_topic.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.pos_postgres_queue.arn
}

# Allow SNS to send messages to SQS
resource "aws_sqs_queue_policy" "sns_to_pg_sqs" {
  queue_url = aws_sqs_queue.pos_postgres_queue.url
  policy    = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": "*",
    "Action": "SQS:SendMessage",
    "Resource": "${aws_sqs_queue.pos_postgres_queue.arn}",
    "Condition": {
      "ArnEquals": {"aws:SourceArn": "${aws_sns_topic.valid_topic.arn}"}
    }
  }]
}
EOF
}

# S3 bucket for saving transactions
resource "aws_s3_bucket" "txns_bucket" {
  bucket = "pos-transactions-${random_id.suffix.hex}"
  force_destroy = true
}

resource "random_id" "suffix" {
  byte_length = 4
}

# IAM role for validator lambda
resource "aws_iam_role" "validator_lambda_role" {
  name = "validator-lambda-role"
  assume_role_policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Action": "sts:AssumeRole",
    "Principal": {"Service": "lambda.amazonaws.com"},
    "Effect": "Allow"
  }]
}
EOF
}

resource "aws_iam_role_policy_attachment" "validator_lambda_basic" {
  role       = aws_iam_role.validator_lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "validator_lambda_publish_sns" {
  name = "publish-to-sns-policy"
  role = aws_iam_role.validator_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "sns:Publish",
      "Resource": [
        "${aws_sns_topic.valid_topic.arn}",
        "${aws_sns_topic.invalid_topic.arn}"
      ]
    }
  ]
}
EOF
}

resource "aws_iam_role_policy" "validator_lambda_kinesis_policy" {
  name = "kinesis-policy"
  role = aws_iam_role.validator_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "kinesis:DescribeStream",
        "kinesis:GetRecords",
        "kinesis:GetShardIterator",
        "kinesis:ListStreams",
        "kinesis:ListShards",
        "kinesis:DescribeStreamSummary"
      ],
      "Resource": "${aws_kinesis_stream.pos_stream.arn}"
    }
  ]
}
EOF
}

# Validator Lambda
resource "aws_lambda_function" "validator_lambda" {
  function_name = "pos-transactions-validator"
  handler       = "transactions_validator.lambda_handler"
  runtime       = var.lambda_runtime
  role          = aws_iam_role.validator_lambda_role.arn
  filename      = "transactions_validator.zip"
  source_code_hash = base64sha256(filebase64("transactions_validator.zip"))
  timeout       = var.lambda_timeout
  environment {
    variables = {
      SNS_TOPIC_ARN    = aws_sns_topic.valid_topic.arn
      INVALID_SNS_TOPIC_ARN = aws_sns_topic.invalid_topic.arn
    }
  }
}

resource "aws_lambda_event_source_mapping" "validator_kinesis_trigger" {
  event_source_arn  = aws_kinesis_stream.pos_stream.arn
  function_name     = aws_lambda_function.validator_lambda.arn
  starting_position = "LATEST"
  batch_size        = 100
  enabled           = true
  function_response_types = ["ReportBatchItemFailures"]
}

# IAM role for s3_saver lambda
resource "aws_iam_role" "s3_saver_lambda_role" {
  name = "s3-saver-lambda-role"
  assume_role_policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Action": "sts:AssumeRole",
    "Principal": {"Service": "lambda.amazonaws.com"},
    "Effect": "Allow"
  }]
}
EOF
}

resource "aws_iam_role_policy_attachment" "s3_saver_lambda_basic" {
  role       = aws_iam_role.s3_saver_lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "s3_saver_lambda_sqs_policy" {
  name = "sqs-policy"
  role = aws_iam_role.s3_saver_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl"
    ],
    "Resource": "${aws_sqs_queue.pos_s3_queue.arn}"
  }]
}
EOF
}

resource "aws_iam_role_policy" "s3_saver_lambda_s3_policy" {
  name = "s3-policy"
  role = aws_iam_role.s3_saver_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": [
      "s3:PutObject",
      "s3:PutObjectAcl"
    ],
    "Resource": "${aws_s3_bucket.txns_bucket.arn}/*"
  }]
}
EOF
}

# S3 Saver Lambda
resource "aws_lambda_function" "s3_saver_lambda" {
  function_name = "s3-transactions-saver"
  handler       = "s3_saver.lambda_handler"
  runtime       = var.lambda_runtime
  role          = aws_iam_role.s3_saver_lambda_role.arn
  filename      = "s3_saver.zip" # Provide your zip file
  source_code_hash = base64sha256(filebase64("s3_saver.zip"))
  timeout       = var.lambda_timeout
  environment {
    variables = {
      S3_BUCKET = aws_s3_bucket.txns_bucket.bucket
    }
  }
}

resource "aws_lambda_event_source_mapping" "s3_saver_sqs_trigger" {
  event_source_arn = aws_sqs_queue.pos_s3_queue.arn
  function_name    = aws_lambda_function.s3_saver_lambda.arn
  batch_size       = 100
  enabled          = true
  maximum_batching_window_in_seconds = 1
  function_response_types = ["ReportBatchItemFailures"]
}

# RDS Instance
resource "aws_db_subnet_group" "rds_subnet_group" {
  name       = "private-subnet-group"
  description = "Private subnet group for RDS instance"
  subnet_ids = [aws_subnet.private_a.id, aws_subnet.private_b.id]
}

resource "aws_security_group" "rds_loader_lambda_sg" {
  name        = "rds-loader-lambda-sg"
  description = "Security group for RDS loader lambda"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_egress_rule" "allow_outbound_to_rds_sg" {
  security_group_id = aws_security_group.rds_loader_lambda_sg.id
  referenced_security_group_id = aws_security_group.rds_sg.id
  ip_protocol       = "-1"
}

resource "aws_db_instance" "pos_rds" {
  identifier              = "pos-transactions-cluster"
  allocated_storage       = 20
  engine                  = "postgres"
  engine_version          = "17.4"
  instance_class          = "db.t4g.micro"
  db_name                 = "sales"
  username                = var.db_username
  password                = var.db_password
  db_subnet_group_name    = aws_db_subnet_group.rds_subnet_group.name
  vpc_security_group_ids  = [aws_security_group.rds_sg.id]
  publicly_accessible     = false
  skip_final_snapshot     = true
  deletion_protection     = false
  multi_az                = false
  auto_minor_version_upgrade = true
  backup_retention_period = 0
}

# IAM role for s3_saver lambda
resource "aws_iam_role" "rds_loader_lambda_role" {
  name = "rds-loader-lambda-role"
  assume_role_policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Action": "sts:AssumeRole",
    "Principal": {"Service": "lambda.amazonaws.com"},
    "Effect": "Allow"
  }]
}
EOF
}

resource "aws_iam_role_policy_attachment" "rds_loader_lambda_basic" {
  role       = aws_iam_role.rds_loader_lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "rds_loader_lambda_sqs_policy" {
  name = "rds-loader-lambda-sqs-policy"
  role = aws_iam_role.rds_loader_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl"
    ],
    "Resource": "${aws_sqs_queue.pos_postgres_queue.arn}"
  }]
}
EOF
}

resource "aws_iam_role_policy" "rds_loader_lambda_vpc_policy" {
  name = "rds-loader-lambda-vpc-policy"
  role = aws_iam_role.rds_loader_lambda_role.id
  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:CreateNetworkInterface",
        "ec2:DescribeNetworkInterfaces",
        "ec2:DeleteNetworkInterface",
        "ec2:DescribeVpcs",
        "ec2:DescribeSubnets",
        "ec2:DescribeSecurityGroups"
      ],
      "Resource": "*"
    }
  ]
}
EOF
}

resource "aws_lambda_function" "rds_loader_lambda" {
  function_name = "rds-transactions-loader"
  handler       = "rds_loader.lambda_handler"
  runtime       = var.lambda_runtime
  role          = aws_iam_role.rds_loader_lambda_role.arn
  filename      = "rds_loader.zip" 
  source_code_hash = base64sha256(filebase64("rds_loader.zip"))
  timeout       = var.lambda_timeout
  environment {
    variables = {
      DB_HOST     = aws_db_instance.pos_rds.address
      DB_PORT     = aws_db_instance.pos_rds.port
      DB_NAME     = aws_db_instance.pos_rds.db_name
      DB_USER     = aws_db_instance.pos_rds.username
      DB_PASSWORD = aws_db_instance.pos_rds.password
    }
  }
  vpc_config {
    subnet_ids         = [aws_subnet.private_a.id, aws_subnet.private_b.id]
    security_group_ids = [aws_security_group.rds_loader_lambda_sg.id]
  }
}

resource "aws_lambda_event_source_mapping" "rds_loader_sqs_trigger" {
  event_source_arn = aws_sqs_queue.pos_postgres_queue.arn
  function_name    = aws_lambda_function.rds_loader_lambda.arn
  batch_size       = 100
  maximum_batching_window_in_seconds = 1
  enabled          = true
}
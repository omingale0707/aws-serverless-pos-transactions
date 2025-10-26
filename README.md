# AWS Serverless Event-driven pipeline for Point-of-Sales transactions 

This project simulates point-of-sale (POS) transactions for a clothing store and demonstrates an event-driven AWS architecture using Kinesis stream, Lambda, SQS, SNS, S3, and RDS (Postgres). The purpose of this project is to showcase how a serverless architecture can provide cost-effective, near real-time and event-driven for a usecase like processing and storing transactions.

> [!WARNING]
> Some of the AWS services will cost you, though a small amount. Please be careful and monitor your AWS bill.

## Architecture

![Architecture diagram of the project](images/architecture.png "Serverless Architecture")

- The transactions are put into the kinesis stream by the servers on the store (simulated by the `data_publisher.py` script)
- Each transaction is validated and sent to the respective sns topic, which sources downstream consumers
- The valid topic is subscribed by each of the consumers using a queue. Same can be done for invalid topic, but not demonstrated in this project
- The transactions are saved in an s3 bucket as json files. These can be used for archival, reconciliation, etc
- The transactions are also loaded into a rds postgres instance. As these transactions are loaded in near real-time (3-5 seconds), various applications can use this data for understanding real-time sales and other metrics

## Features

- Using terraform to simply get the infrastructure up and running, and destroy when done
- Control the number of transactions valid and invalid transactions generated, and transactions per second using the publisher script
- Sample Lambda functions for validation, saving to S3 and loading to RDS
- Creating RDS in a private VPC, and handling the connectivity to it

## Prerequisites

- Linux based environment (On windows, use [WSL](https://learn.microsoft.com/en-us/windows/wsl/install))
- [Terraform](https://www.terraform.io/downloads.html) >= 1.2
- [uv](https://docs.astral.sh/uv/getting-started/installation/) >= 0.5.10
- [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- AWS account and credentials configured (`aws configure`)
- IAM permissions to create resources (Kinesis, Lambda, SQS, SNS, S3, RDS, VPC, EC2) for that user

## Setup

### 1. Clone the repository

```bash
git clone https://github.com/omingale0707/aws-serverless-pos-transactions.git
cd aws-serverless-pos-transactions
```

### 2. Configure Terraform variables

Create a `terraform.tfvars` file and add below variables and set their values according to you. 

> [!CAUTION]
> Do not push this file into your github repo as this contains passwords. Its a bad practice

| Variable | Description | Example |
| :--- | :--- | :--- | 
| region | The region of your AWS account in which you want to create the infra | `region = "ap-south-1"` |
| vpc_id | The default VPC for that region | |
| az1, az2 | Any availability zone of that region | `az1 = "ap-south-1a"` |
| cidr_block_1, cidr_block_2 | CIDR block for your private subnet 1. Choose a range which is not already used in the public subnets | `cidr_block_1 = "172.31.48.0/20"` |
| key_name | Name of the key-pair used for the jump-box ec2 instance | |
| db_username | Username for the RDS instance | |
| db_password | Password for the RDS instance | |

### 3. Setup your virtual environment

Make sure your are in the root of the project. Create a python virtual environment using `uv`
```bash
uv venv -p 3.12
```

Install the required packages
```bash
uv pip install -r requirements.txt
```

### 4. Package Lambda functions

Package all Lambda functions:

```bash
chmod +x package_lambdas.sh
./package_lambdas.sh
```

This creates zip files for each Lambda in the project root.

### 5. Create ssh key-pair for jump-box ec2 instance from AWS console

In your AWS account, go to `EC2` -> `Network & Security` -> `Key Pairs` -> `Create key pair`
Fill the details like shown below, with a name of your choice
![Key pair creation using AWS console](images/key-pair-creation.png "Create key pair")

Click on **Create key pair** and it should download the `<key-pair-name>.pem` file. Make sure the variable `key-name` is set with the same value of the name.

This can be used to connect to the RDS database using jump-box EC2 instance from you local machine using a client (pgAdmin, DBeaver, etc).

### 6. Deploy AWS infrastructure

```bash
terraform init
terraform plan
terraform apply
```

This will provision all required AWS resources.

### 7. Create the transactions table in RDS

Create a ssh tunnel to remote RDS for connecting from your local machine
```bash
ssh -i <path-to-pem-file> -f -N -L 5432:<rds-cluster-endpoint>:5432 ec2-user@<public-ip-address-of-ec2> -v
```

Now you can connect to postgres instance via client like pgAdmin.

Host name - `localhost`

Port - `5432`

Username and Password will be same as what you set

After you have connected successfully, run the ddl statement from `ddls/pos_transactions.sql`.

This will create the required table

### 8. Generate and publish transactions

Run the data publisher script to send transactions to Kinesis:

```bash
python data_publisher.py --num_stores 3 --num_transactions 100 --stream_name pos-transactions-stream --interval 1 --invalid_percent 5
```

Adjust parameters as needed.

### 9. See the pipeline run

Now you should be able to see-

1. The transactions are captured as compressesd json files in the S3 bucket
2. The transactions are loaded into the `pos.transactions` table



## Cleanup

To destroy all AWS resources:

```bash
terraform destroy
```
This might take some time (~25 minutes)

> The log groups don't get destroyed through terraform, so go ahead and delete the logs from cloudwatch using aws console

## Conclusion

This serverless architecture can power a small-medium sized business with ease and at a cheap price.

## Future Enhancements
This project is by no means at production level. To improve the reliability and performance of this setup, following additional things must be taken care of in production

- Adding Dead Letter Queues to the SQS
- Using RDS proxy and client side connection pooling
- Data model the tables in RDS to better serve downstream processes
- Using secret manager and IAM best practices for security

## Notes

- Never commit secrets or AWS credentials to version control.
- For production, use remote state and proper secrets management (e.g., AWS Secrets Manager).
- You may need to adjust VPC/subnet IDs and security groups for your environment.

## License

MIT

---

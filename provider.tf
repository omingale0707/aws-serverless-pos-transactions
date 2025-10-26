provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "Point of Sales Transactions Project"
    }
  }
}
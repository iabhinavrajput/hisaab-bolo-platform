terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.75" }
  }

  # The bucket comes from ../bootstrap: terraform init -backend-config=bucket=<name>
  backend "s3" {
    key          = "platform/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true # two people cannot change it at the same time
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = { project = "hisaab-bolo", managed-by = "terraform", part = "platform" }
  }
}

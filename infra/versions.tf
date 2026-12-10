terraform {
  required_version = ">= 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # state は S3 に置く（暗号化・バージョン管理あり）。PC を替えても `terraform init` だけで続きから使える。
  # バケットは Terraform の管理外で先に作る（作り方は README の「Terraform の state（S3）」）。
  # use_lockfile：S3 だけで同時実行を防ぐロック（DynamoDB は不要）
  backend "s3" {
    bucket       = "matsushin-cowork-hub-tfstate"
    key          = "cowork-hub/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}

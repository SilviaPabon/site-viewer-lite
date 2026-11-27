# Versions are pinned so every `init` installs compatible tools.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = { # makes the Lambda zip
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = "us-east-2"
  default_tags {
    tags = { Project = "site-viewer-lite", ManagedBy = "terraform" }
  }
}

# CloudFront only accepts certificates from us-east-1, so this second provider is used for that alone.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
  default_tags {
    tags = { Project = "site-viewer-lite", ManagedBy = "terraform" }
  }
}

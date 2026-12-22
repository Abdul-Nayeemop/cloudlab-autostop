provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "cloud-lab"
      ManagedBy = "terraform"
    }
  }
}
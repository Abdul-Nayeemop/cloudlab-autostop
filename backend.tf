terraform {
  backend "s3" {
    bucket       = "cloudlab-tfstate-896960250364"
    key          = "cloudlab-autostop/terraform.tfstate"
    region       = "ap-southeast-2"
    encrypt      = true
    use_lockfile = true
  }
}
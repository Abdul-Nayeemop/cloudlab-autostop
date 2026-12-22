variable "aws_region" {
  type    = string
  default = "ap-southeast-2"
}

variable "project_name" {
  type    = string
  default = "cloudlab-autostop"
}

variable "dry_run" {
  description = "\"true\" = only log what would be stopped; \"false\" = really stop"
  type        = string
  default     = "true"
}

variable "schedule" {
  description = "When to run (EventBridge Scheduler cron, in Asia/Kolkata time)"
  type        = string
  default     = "cron(0 23 * * ? *)"
}

variable "alert_email" {
  description = "Email address for stop alerts"
  type        = string
}
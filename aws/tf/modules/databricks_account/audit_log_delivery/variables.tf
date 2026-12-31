variable "aws_assume_partition" {
  description = "AWS partition to use for assume role policies"
  type        = string
  default     = "aws"
}

variable "databricks_account_id" {
  description = "ID of the Databricks account."
  type        = string
}

variable "object_access_principal_arns" {
  description = "ARN patterns, besides the delivery role, that keep read, write and delete access to log files; all others are denied. Null adds no Deny."
  type        = list(string)
  default     = null
}

variable "object_lock_mode" {
  description = "S3 Object Lock mode for log files, GOVERNANCE or COMPLIANCE. Null leaves Object Lock off."
  type        = string
  default     = null
}

variable "resource_prefix" {
  description = "Prefix for the resource names."
  type        = string
}

variable "retention_days" {
  description = "Days each log file is kept, and locked when object_lock_mode is set. Null keeps files until deleted."
  type        = number
  default     = null
}

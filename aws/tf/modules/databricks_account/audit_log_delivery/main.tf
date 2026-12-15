# Terraform Documentation: https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/mws_log_delivery

# S3 Bucket
resource "aws_s3_bucket" "log_delivery" {
  bucket        = "${var.resource_prefix}-audit-log-delivery"
  force_destroy = true
  tags = {
    Name    = "${var.resource_prefix}-audit-log-delivery"
    Project = var.resource_prefix
  }
}

# S3 Public Access Block
resource "aws_s3_bucket_public_access_block" "log_delivery" {
  bucket                  = aws_s3_bucket.log_delivery.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
  depends_on              = [aws_s3_bucket.log_delivery]
}

# S3 Bucket Versioning
resource "aws_s3_bucket_versioning" "log_delivery_versioning" {
  bucket = aws_s3_bucket.log_delivery.id
  versioning_configuration {
    status = var.object_lock_mode == null ? "Disabled" : "Enabled"
  }
}

# S3 Object Lock
# Once on, Object Lock can't be turned off and versioning can't be suspended.
resource "aws_s3_bucket_object_lock_configuration" "log_delivery" {
  count  = var.object_lock_mode == null ? 0 : 1
  bucket = aws_s3_bucket.log_delivery.id

  rule {
    default_retention {
      mode = var.object_lock_mode
      days = var.retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.log_delivery_versioning]
}

# S3 Lifecycle
resource "aws_s3_bucket_lifecycle_configuration" "log_delivery" {
  count  = var.retention_days == null ? 0 : 1
  bucket = aws_s3_bucket.log_delivery.id

  rule {
    id     = "expire-audit-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.retention_days
    }

    # Lifecycle can't delete a locked version, so the lock sets how long each version is kept.
    # See https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-lock-managing.html
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.log_delivery_versioning]
}

# Bucket Policy Data Source
data "databricks_aws_bucket_policy" "log_delivery" {
  full_access_role = aws_iam_role.log_delivery.arn
  aws_partition    = var.aws_assume_partition
  bucket           = aws_s3_bucket.log_delivery.bucket
}

# Bucket Policy Document
data "aws_iam_policy_document" "log_delivery_bucket" {
  source_policy_documents = [data.databricks_aws_bucket_policy.log_delivery.json]

  dynamic "statement" {
    for_each = var.object_access_principal_arns == null ? [] : [var.object_access_principal_arns]

    content {
      sid       = "DenyObjectAccessToOtherPrincipals"
      effect    = "Deny"
      actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion", "s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
      resources = ["${aws_s3_bucket.log_delivery.arn}/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }

      condition {
        test     = "ArnNotLike"
        variable = "aws:PrincipalArn"
        values   = concat([aws_iam_role.log_delivery.arn], statement.value)
      }
    }
  }
}

# Bucket Policy
resource "aws_s3_bucket_policy" "log_delivery" {
  bucket = aws_s3_bucket.log_delivery.id
  policy = data.aws_iam_policy_document.log_delivery_bucket.json
}

# Assume Role
data "databricks_aws_assume_role_policy" "log_delivery" {
  external_id      = var.databricks_account_id
  for_log_delivery = true
  aws_partition    = var.aws_assume_partition
}

# IAM Role
resource "aws_iam_role" "log_delivery" {
  name               = "${var.resource_prefix}-audit-log-delivery-role"
  description        = "(${var.resource_prefix}) Audit Log Delivery role"
  assume_role_policy = data.databricks_aws_assume_role_policy.log_delivery.json
  tags = {
    Name    = "${var.resource_prefix}-audit-log-delivery-role"
    Project = var.resource_prefix
  }
}

# Inline Role Policy
# Grants the log delivery role explicit S3 permissions on the bucket, matching Databricks' documented
# log delivery credential setup. Required in addition to the bucket policy. Object-level statements are
# scoped to the delivery_path_prefix ("audit-logs") used by databricks_mws_log_delivery below.
resource "aws_iam_role_policy" "log_delivery" {
  name = "${var.resource_prefix}-audit-log-delivery-inline"
  role = aws_iam_role.log_delivery.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "GetBucketLocation"
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation"]
        Resource = aws_s3_bucket.log_delivery.arn
      },
      {
        Sid    = "ObjectAccess"
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:DeleteObject",
          "s3:GetObject",
          "s3:ListMultipartUploadParts",
          "s3:PutObject",
          "s3:PutObjectAcl",
        ]
        Resource = [
          "${aws_s3_bucket.log_delivery.arn}/audit-logs/",
          "${aws_s3_bucket.log_delivery.arn}/audit-logs/*",
        ]
      },
      {
        Sid      = "ListBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:ListBucketMultipartUploads"]
        Resource = aws_s3_bucket.log_delivery.arn
      },
    ]
  })
}

# Wait for Role
resource "time_sleep" "wait" {
  depends_on = [
    aws_iam_role.log_delivery,
    aws_iam_role_policy.log_delivery
  ]
  create_duration = "10s"
}

# Log Credential
resource "databricks_mws_credentials" "log_writer" {
  credentials_name = "${var.resource_prefix}-audit-log-delivery-credential"
  role_arn         = aws_iam_role.log_delivery.arn
  depends_on = [
    time_sleep.wait
  ]
}

# Log Storage Configuration
resource "databricks_mws_storage_configurations" "log_bucket" {
  account_id                 = var.databricks_account_id
  storage_configuration_name = "${var.resource_prefix}-audit-log-delivery-storage"
  bucket_name                = aws_s3_bucket.log_delivery.bucket
}

# Log Delivery
resource "databricks_mws_log_delivery" "audit_logs" {
  account_id               = var.databricks_account_id
  credentials_id           = databricks_mws_credentials.log_writer.credentials_id
  storage_configuration_id = databricks_mws_storage_configurations.log_bucket.storage_configuration_id
  delivery_path_prefix     = "audit-logs"
  config_name              = "Audit Logs"
  log_type                 = "AUDIT_LOGS"
  output_format            = "JSON"

  # Lock first, so the first delivered files get a retention period.
  depends_on = [aws_s3_bucket_object_lock_configuration.log_delivery]
}
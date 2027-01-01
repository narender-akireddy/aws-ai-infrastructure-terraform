# Dev environment tests (mocked providers): bucket hardening, ECR
# settings, and the EBS CSI addon wiring the modules don't cover.

mock_provider "aws" {
  # The VPC module slices this list to az_count (3) — a bare mock
  # returns too few names and the plan fails before any assertion.
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }
}
mock_provider "tls" {}

variables {
  cluster_name = "test-cluster"
}

run "model_bucket_is_versioned_encrypted_and_private" {
  command = plan

  assert {
    condition     = aws_s3_bucket_versioning.models.versioning_configuration[0].status == "Enabled"
    error_message = "model bucket must keep versioning enabled (model artifacts are overwritten, never lost)"
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.models.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "model bucket must default to AES256 server-side encryption"
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.models.block_public_acls &&
      aws_s3_bucket_public_access_block.models.block_public_policy &&
      aws_s3_bucket_public_access_block.models.ignore_public_acls &&
      aws_s3_bucket_public_access_block.models.restrict_public_buckets
    )
    error_message = "model bucket must block every form of public access"
  }
}

run "ecr_scans_on_push_and_defaults_mutable" {
  command = plan

  assert {
    condition     = aws_ecr_repository.ai_inference.image_tag_mutability == "MUTABLE"
    error_message = "ECR tags default to MUTABLE in dev (easy re-push while iterating)"
  }

  assert {
    condition     = aws_ecr_repository.ai_inference.image_scanning_configuration[0].scan_on_push == true
    error_message = "ECR must scan images on push"
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.ai_inference.policy).rules[0].selection.countNumber == 10
    error_message = "ECR lifecycle policy must keep only the last 10 images"
  }
}

run "ecr_immutable_tags_when_requested" {
  command = plan

  variables {
    ecr_image_tag_mutability = "IMMUTABLE"
  }

  assert {
    condition     = aws_ecr_repository.ai_inference.image_tag_mutability == "IMMUTABLE"
    error_message = "ecr_image_tag_mutability=IMMUTABLE must reach the repository (SHA-tagged CI deploys must not be overwritable)"
  }
}

run "ecr_keep_image_count_is_configurable" {
  command = plan

  variables {
    ecr_keep_image_count = 25
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.ai_inference.policy).rules[0].selection.countNumber == 25
    error_message = "ecr_keep_image_count must reach the lifecycle policy countNumber"
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.ai_inference.policy).rules[0].description == "Keep the last 25 images"
    error_message = "lifecycle policy description must match the configured keep count (operators read it in the ECR console)"
  }
}

run "ebs_csi_addon_uses_iam_module_role" {
  command = plan

  assert {
    condition     = aws_eks_addon.ebs_csi.addon_name == "aws-ebs-csi-driver"
    error_message = "the EBS CSI addon must be installed for persistent volumes"
  }

  # service_account_role_arn isn't value-asserted: a computed ARN is
  # unknown at plan, and mocked apply fails ARN format validation.
  # The IAM module tests pin the role itself.

  assert {
    condition     = aws_eks_addon.ebs_csi.cluster_name == module.eks.cluster_name
    error_message = "EBS CSI addon must target the cluster this environment creates"
  }
}

run "model_bucket_expires_old_versions" {
  command = plan

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.models.rule).noncurrent_version_expiration[0].noncurrent_days == 90
    error_message = "old model versions should expire after 90 days by default (versioning without expiry bills forever)"
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.models.rule).abort_incomplete_multipart_upload[0].days_after_initiation == 7
    error_message = "incomplete multipart uploads should be aborted after 7 days"
  }
}

run "model_version_expiry_is_configurable" {
  command = plan

  variables {
    model_noncurrent_version_expiration_days = 30
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.models.rule).noncurrent_version_expiration[0].noncurrent_days == 30
    error_message = "model_noncurrent_version_expiration_days must reach the lifecycle rule"
  }
}

run "rejects_malformed_region_and_cluster_version" {
  command = plan

  variables {
    region          = "us_east_1"
    cluster_version = "v1.30"
  }

  expect_failures = [var.region, var.cluster_version]
}

run "rejects_cluster_name_with_spaces" {
  command = plan

  variables {
    cluster_name = "ai platform dev"
  }

  expect_failures = [var.cluster_name]
}

run "rejects_fractional_counts" {
  command = plan

  variables {
    # ECR countNumber and S3 noncurrent_days are whole numbers; 10.5
    # would only fail when AWS validates the lifecycle policies.
    ecr_keep_image_count                     = 10.5
    model_noncurrent_version_expiration_days = 90.5
  }

  expect_failures = [var.ecr_keep_image_count, var.model_noncurrent_version_expiration_days]
}

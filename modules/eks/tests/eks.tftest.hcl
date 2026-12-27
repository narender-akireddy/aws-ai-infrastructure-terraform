# Unit tests for the EKS module using mocked providers.
# Run with: terraform test (no AWS account or credentials needed).

mock_provider "aws" {}
mock_provider "tls" {}

variables {
  cluster_name       = "test-cluster"
  vpc_id             = "vpc-0123456789abcdef0"
  private_subnet_ids = ["subnet-private-a", "subnet-private-b"]
  public_subnet_ids  = ["subnet-public-a", "subnet-public-b"]
}

run "gpu_node_group_disabled_by_default" {
  command = plan

  assert {
    condition     = length(aws_eks_node_group.gpu) == 0
    error_message = "GPU node group must not be created unless enable_gpu_node_group is true"
  }

  assert {
    condition     = aws_eks_node_group.general.disk_size == 20
    error_message = "general node group should default to a 20 GiB disk"
  }
}

run "gpu_node_group_created_with_taint_when_enabled" {
  command = plan

  variables {
    enable_gpu_node_group = true
  }

  assert {
    condition     = length(aws_eks_node_group.gpu) == 1
    error_message = "GPU node group should be created when enable_gpu_node_group is true"
  }

  assert {
    condition     = one(aws_eks_node_group.gpu[0].taint).key == "nvidia.com/gpu"
    error_message = "GPU node group must be tainted nvidia.com/gpu so CPU workloads stay off it"
  }

  assert {
    condition     = one(aws_eks_node_group.gpu[0].taint).effect == "NO_SCHEDULE"
    error_message = "GPU taint effect should be NO_SCHEDULE"
  }

  assert {
    condition     = aws_eks_node_group.gpu[0].disk_size == 100
    error_message = "GPU node group should default to a 100 GiB disk (LLM images + model cache)"
  }
}

run "disk_sizes_are_configurable" {
  command = plan

  variables {
    enable_gpu_node_group = true
    general_disk_size_gb  = 30
    gpu_disk_size_gb      = 150
  }

  assert {
    condition     = aws_eks_node_group.general.disk_size == 30
    error_message = "general_disk_size_gb should reach the general node group"
  }

  assert {
    condition     = aws_eks_node_group.gpu[0].disk_size == 150
    error_message = "gpu_disk_size_gb should reach the GPU node group"
  }
}

run "capacity_type_defaults_to_on_demand" {
  command = plan

  variables {
    enable_gpu_node_group = true
  }

  assert {
    condition     = aws_eks_node_group.general.capacity_type == "ON_DEMAND"
    error_message = "general node group should default to ON_DEMAND capacity"
  }

  assert {
    condition     = aws_eks_node_group.gpu[0].capacity_type == "ON_DEMAND"
    error_message = "GPU node group should default to ON_DEMAND capacity"
  }
}

run "capacity_type_is_configurable_per_node_group" {
  command = plan

  variables {
    enable_gpu_node_group = true
    general_capacity_type = "SPOT"
    gpu_capacity_type     = "SPOT"
  }

  assert {
    condition     = aws_eks_node_group.general.capacity_type == "SPOT"
    error_message = "general_capacity_type should reach the general node group"
  }

  assert {
    condition     = aws_eks_node_group.gpu[0].capacity_type == "SPOT"
    error_message = "gpu_capacity_type should reach the GPU node group"
  }
}

run "cluster_log_types_default_to_all_five" {
  command = plan

  assert {
    condition     = length(aws_eks_cluster.this.enabled_cluster_log_types) == 5
    error_message = "cluster should log all five control-plane types by default"
  }

  assert {
    condition = alltrue([
      for t in ["api", "audit", "authenticator", "controllerManager", "scheduler"] :
      contains(aws_eks_cluster.this.enabled_cluster_log_types, t)
    ])
    error_message = "default cluster log types should be api, audit, authenticator, controllerManager, scheduler"
  }
}

run "cluster_log_types_are_configurable" {
  command = plan

  variables {
    cluster_log_types = ["api", "audit"]
  }

  assert {
    condition     = length(aws_eks_cluster.this.enabled_cluster_log_types) == 2
    error_message = "cluster_log_types override should reach the cluster"
  }

  assert {
    condition = alltrue([
      for t in ["api", "audit"] :
      contains(aws_eks_cluster.this.enabled_cluster_log_types, t)
    ])
    error_message = "cluster should log only api and audit when configured so"
  }
}

run "secrets_encryption_is_enabled" {
  command = plan

  assert {
    condition     = contains(aws_eks_cluster.this.encryption_config[0].resources, "secrets")
    error_message = "cluster must encrypt Kubernetes secrets with the KMS key"
  }

  assert {
    condition     = aws_kms_key.eks.enable_key_rotation == true
    error_message = "KMS key rotation should be on"
  }
}

run "kms_deletion_window_defaults_to_seven_days" {
  command = plan

  assert {
    condition     = aws_kms_key.eks.deletion_window_in_days == 7
    error_message = "KMS deletion window should default to 7 days (dev clusters get torn down and rebuilt)"
  }
}

run "kms_deletion_window_is_configurable" {
  command = plan

  variables {
    kms_deletion_window_days = 30
  }

  assert {
    condition     = aws_kms_key.eks.deletion_window_in_days == 30
    error_message = "kms_deletion_window_days=30 must reach the KMS key (longer window = more time to cancel an accidental destroy)"
  }
}

run "gpu_min_size_defaults_to_zero" {
  command = plan

  variables {
    enable_gpu_node_group = true
  }

  assert {
    condition     = one(aws_eks_node_group.gpu[0].scaling_config).min_size == 0
    error_message = "GPU node group should scale to zero by default (a warm g5 bills around the clock)"
  }
}

run "gpu_min_size_is_configurable" {
  command = plan

  variables {
    enable_gpu_node_group = true
    gpu_min_size          = 1
  }

  assert {
    condition     = one(aws_eks_node_group.gpu[0].scaling_config).min_size == 1
    error_message = "gpu_min_size=1 should keep one warm GPU node"
  }
}

run "public_access_cidrs_must_be_cidrs" {
  command = plan

  variables {
    public_access_cidrs = ["203.0.113.10"]
  }

  expect_failures = [
    var.public_access_cidrs,
  ]
}

run "node_group_sizes_must_be_whole_and_sane" {
  command = plan

  variables {
    general_max_size = 0
    gpu_desired_size = 1.5
  }

  expect_failures = [
    var.general_max_size,
    var.gpu_desired_size,
  ]
}

run "instance_types_must_not_be_empty" {
  command = plan

  variables {
    general_instance_types = []
  }

  expect_failures = [
    var.general_instance_types,
  ]
}

run "general_scaling_must_be_ordered" {
  command = plan

  variables {
    general_min_size     = 3
    general_desired_size = 2
    general_max_size     = 3
  }

  expect_failures = [
    aws_eks_node_group.general,
  ]
}

run "gpu_scaling_must_be_ordered" {
  command = plan

  variables {
    enable_gpu_node_group = true
    gpu_desired_size      = 3
    gpu_max_size          = 2
  }

  expect_failures = [
    aws_eks_node_group.gpu,
  ]
}

run "private_subnets_must_be_two_distinct" {
  command = plan

  variables {
    private_subnet_ids = ["subnet-private-a", "subnet-private-a"]
  }

  expect_failures = [
    var.private_subnet_ids,
  ]
}

run "public_and_private_subnets_must_not_overlap" {
  command = plan

  variables {
    public_subnet_ids = ["subnet-private-a", "subnet-public-b"]
  }

  expect_failures = [
    aws_eks_cluster.this,
  ]
}

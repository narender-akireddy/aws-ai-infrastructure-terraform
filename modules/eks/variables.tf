variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS control plane"
  type        = string
  default     = "1.30"

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.cluster_version))
    error_message = "cluster_version must look like 1.30."
  }
}

variable "cluster_log_types" {
  description = "EKS control-plane log types sent to CloudWatch. All five by default; trim to e.g. [\"api\", \"audit\"] to cut log volume and cost in a dev cluster."
  type        = list(string)
  default     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  validation {
    condition = length(var.cluster_log_types) > 0 && alltrue([
      for t in var.cluster_log_types :
      contains(["api", "audit", "authenticator", "controllerManager", "scheduler"], t)
    ])
    error_message = "cluster_log_types must be a non-empty list drawn from api, audit, authenticator, controllerManager, scheduler."
  }
}

variable "vpc_id" {
  description = "ID of the VPC the cluster runs in"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the control plane ENIs and nodes"
  type        = list(string)

  validation {
    # EKS needs subnets in at least two AZs; the IDs alone can't prove
    # the AZs differ, but two distinct IDs is the floor worth checking
    # here instead of failing minutes into cluster creation.
    condition     = length(distinct(var.private_subnet_ids)) >= 2 && alltrue([for id in var.private_subnet_ids : length(trimspace(id)) > 0])
    error_message = "private_subnet_ids must list at least two distinct subnet IDs (EKS needs subnets in two or more AZs)."
  }
}

variable "public_subnet_ids" {
  description = "Public subnet IDs (also attached to the cluster so ELBs can be placed)"
  type        = list(string)

  validation {
    condition     = length(distinct(var.public_subnet_ids)) == length(var.public_subnet_ids) && alltrue([for id in var.public_subnet_ids : length(trimspace(id)) > 0])
    error_message = "public_subnet_ids must not repeat a subnet ID or contain blank entries."
  }
}

variable "endpoint_public_access" {
  description = "Expose the Kubernetes API publicly. Convenient for a portfolio/dev cluster; restrict with public_access_cidrs or turn off for production."
  type        = bool
  default     = true
}

variable "public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for c in var.public_access_cidrs : can(cidrhost(c, 0))])
    error_message = "public_access_cidrs entries must be CIDR blocks, e.g. [\"203.0.113.10/32\"]."
  }
}

variable "general_instance_types" {
  description = "Instance types for the general (CPU) node group"
  type        = list(string)
  default     = ["t3.medium"]

  validation {
    condition     = length(var.general_instance_types) > 0 && alltrue([for t in var.general_instance_types : length(trimspace(t)) > 0])
    error_message = "general_instance_types must name at least one instance type."
  }
}

variable "general_desired_size" {
  description = "Desired node count for the general node group"
  type        = number
  default     = 2

  validation {
    condition     = var.general_desired_size >= 0 && var.general_desired_size == floor(var.general_desired_size)
    error_message = "general_desired_size must be a whole number, 0 or more."
  }
}

variable "general_min_size" {
  description = "Minimum node count for the general node group"
  type        = number
  default     = 1

  validation {
    condition     = var.general_min_size >= 0 && var.general_min_size == floor(var.general_min_size)
    error_message = "general_min_size must be a whole number, 0 or more."
  }
}

variable "general_max_size" {
  description = "Maximum node count for the general node group"
  type        = number
  default     = 3

  validation {
    condition     = var.general_max_size >= 1 && var.general_max_size == floor(var.general_max_size)
    error_message = "general_max_size must be a whole number, 1 or more."
  }
}

variable "general_capacity_type" {
  description = "Capacity type for the general node group. SPOT cuts cost ~60-70% for fault-tolerant CPU workloads; ON_DEMAND for anything that must stay up."
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.general_capacity_type)
    error_message = "general_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "general_disk_size_gb" {
  description = "Root volume size (GiB) for general node group nodes"
  type        = number
  default     = 20

  validation {
    condition     = var.general_disk_size_gb >= 20 && var.general_disk_size_gb == floor(var.general_disk_size_gb)
    error_message = "EKS managed node groups require a disk size of at least 20 GiB."
  }
}

variable "enable_gpu_node_group" {
  description = "Create the GPU node group for LLM inference (Project 3). Off by default: g5 instances are the expensive part of this stack."
  type        = bool
  default     = false
}

variable "gpu_instance_types" {
  description = "Instance types for the GPU node group (g5 = NVIDIA A10G)"
  type        = list(string)
  default     = ["g5.xlarge"]

  validation {
    condition     = length(var.gpu_instance_types) > 0 && alltrue([for t in var.gpu_instance_types : length(trimspace(t)) > 0])
    error_message = "gpu_instance_types must name at least one instance type."
  }
}

variable "gpu_desired_size" {
  description = "Desired node count for the GPU node group"
  type        = number
  default     = 1

  validation {
    condition     = var.gpu_desired_size >= 0 && var.gpu_desired_size == floor(var.gpu_desired_size)
    error_message = "gpu_desired_size must be a whole number, 0 or more."
  }
}

variable "gpu_min_size" {
  description = "Minimum node count for the GPU node group. 0 lets it scale to zero between jobs (the cheap default); set 1 to keep a warm GPU node so the first request doesn't wait on a cold start."
  type        = number
  default     = 0

  validation {
    condition     = var.gpu_min_size >= 0 && var.gpu_min_size == floor(var.gpu_min_size)
    error_message = "gpu_min_size must be a whole number, 0 or more."
  }
}

variable "gpu_max_size" {
  description = "Maximum node count for the GPU node group"
  type        = number
  default     = 2

  validation {
    condition     = var.gpu_max_size >= 1 && var.gpu_max_size == floor(var.gpu_max_size)
    error_message = "gpu_max_size must be a whole number, 1 or more."
  }
}

variable "gpu_capacity_type" {
  description = "Capacity type for the GPU node group. SPOT g5 instances are much cheaper for batch inference, but can be reclaimed — keep ON_DEMAND for latency-sensitive serving."
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.gpu_capacity_type)
    error_message = "gpu_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "gpu_disk_size_gb" {
  description = "Root volume size (GiB) for GPU node group nodes. Larger than the general default: LLM serving images and model caches are big."
  type        = number
  default     = 100

  validation {
    condition     = var.gpu_disk_size_gb >= 20 && var.gpu_disk_size_gb == floor(var.gpu_disk_size_gb)
    error_message = "EKS managed node groups require a disk size of at least 20 GiB."
  }
}

variable "kms_deletion_window_days" {
  description = "Days between scheduling the EKS secrets KMS key for deletion and AWS actually deleting it. 7 (the minimum) suits a dev cluster you tear down often; use 30 anywhere the key matters, so an accidental destroy leaves time to cancel."
  type        = number
  default     = 7

  validation {
    # The KMS API only accepts 7-30 days.
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30 && var.kms_deletion_window_days == floor(var.kms_deletion_window_days)
    error_message = "kms_deletion_window_days must be between 7 and 30."
  }
}

variable "tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default     = {}
}

variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name for the EKS cluster and the VPC (subnet tags must match the cluster name)"
  type        = string
  default     = "ai-platform-dev"
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.30"
}

variable "enable_gpu_node_group" {
  description = "Create the GPU node group (Project 3). Off by default — it is the expensive part."
  type        = bool
  default     = false
}

variable "ecr_image_tag_mutability" {
  description = "ECR tag mutability for the ai-inference repo. IMMUTABLE stops a pushed tag from being overwritten (safer for SHA-tagged CI deploys); MUTABLE is friendlier while iterating in dev."
  type        = string
  default     = "MUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.ecr_image_tag_mutability)
    error_message = "ecr_image_tag_mutability must be MUTABLE or IMMUTABLE."
  }
}

variable "ecr_keep_image_count" {
  description = "How many ai-inference images the ECR lifecycle policy keeps before expiring older ones. 10 is plenty for dev rollbacks; raise it when several services or release trains share the repo history."
  type        = number
  default     = 10

  validation {
    condition     = var.ecr_keep_image_count >= 1
    error_message = "ecr_keep_image_count must be at least 1 (a lifecycle policy that keeps nothing would expire every image)."
  }
}

variable "model_noncurrent_version_expiration_days" {
  description = "Days to keep superseded versions of model files in the S3 bucket before expiring them. Versioning is on so an overwrite is never a loss, but without an expiry the old copies bill forever; 90 days keeps a comfortable rollback window."
  type        = number
  default     = 90

  validation {
    condition     = var.model_noncurrent_version_expiration_days >= 1
    error_message = "model_noncurrent_version_expiration_days must be at least 1."
  }
}

variable "tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default = {
    Project     = "ai-infrastructure-portfolio"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

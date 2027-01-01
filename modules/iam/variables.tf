variable "cluster_name" {
  description = "EKS cluster name, used as a prefix for role names"
  type        = string

  validation {
    # Role names are "<cluster>-ai-inference" and IAM caps them at 64
    # characters, so the cluster part gets 51. Catch it here instead
    # of mid-apply, after the cluster itself already exists.
    condition     = can(regex("^[0-9A-Za-z][0-9A-Za-z_-]*$", var.cluster_name)) && length(var.cluster_name) <= 51
    error_message = "cluster_name must start with a letter or digit, use only letters, digits, '-' and '_', and be at most 51 characters (it prefixes IAM role names, which cap at 64)."
  }
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS cluster OIDC provider (for IRSA trust policies)"
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:oidc-provider/\\S+$", var.oidc_provider_arn))
    error_message = "oidc_provider_arn must be an IAM OIDC provider ARN, e.g. arn:aws:iam::123456789012:oidc-provider/oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE."
  }
}

variable "oidc_provider_url" {
  description = "URL of the EKS cluster OIDC provider, with or without https:// (for IRSA trust policies)"
  type        = string

  validation {
    # This string becomes the IAM condition-key prefix verbatim, so a
    # trailing slash or query string silently breaks every IRSA
    # assume-role call instead of failing here.
    condition     = can(regex("^(https://)?[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*[A-Za-z0-9._~-])?$", var.oidc_provider_url))
    error_message = "oidc_provider_url must be the bare issuer host/path (https:// optional, no trailing slash), e.g. oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE."
  }
}

variable "model_bucket_arn" {
  description = "ARN of the S3 bucket holding model artifacts; the ai-inference app role gets read access"
  type        = string

  validation {
    # Bucket ARN only — the module appends /* for the object statement
    # itself, so a pasted object ARN would produce ".../*/*".
    condition     = can(regex("^arn:aws[a-z-]*:s3:::[a-z0-9][a-z0-9.-]*[a-z0-9]$", var.model_bucket_arn))
    error_message = "model_bucket_arn must be a bucket ARN with no key or /* suffix, e.g. arn:aws:s3:::my-model-bucket."
  }
}

variable "ai_inference_namespace" {
  description = "Kubernetes namespace of the ai-inference service account the IRSA role trusts"
  type        = string
  default     = "ai"

  validation {
    # Kubernetes namespaces are DNS labels: lowercase alphanumerics and '-'.
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.ai_inference_namespace)) && length(var.ai_inference_namespace) <= 63
    error_message = "ai_inference_namespace must be a valid Kubernetes namespace (lowercase DNS label)."
  }
}

variable "ai_inference_service_account" {
  description = "Kubernetes service account name the ai-inference IRSA role trusts"
  type        = string
  default     = "ai-inference"

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.ai_inference_service_account)) && length(var.ai_inference_service_account) <= 63
    error_message = "ai_inference_service_account must be a valid Kubernetes service account name (lowercase DNS label)."
  }
}

variable "tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default     = {}
}

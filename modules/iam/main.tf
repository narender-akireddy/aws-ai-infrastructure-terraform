# IRSA roles: pods get AWS permissions through their service account
# instead of sharing the node's. The cluster/node roles live in the eks
# module because IRSA needs the OIDC provider the cluster creates.

locals {
  # Strip https:// — IAM condition keys use the bare host/path.
  oidc_host = replace(var.oidc_provider_url, "https://", "")
}

# EBS CSI driver: bound to ebs-csi-controller-sa in kube-system.

resource "aws_iam_role" "ebs_csi" {
  name = "${var.cluster_name}-ebs-csi"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRoleWithWebIdentity"
      Effect = "Allow"
      Principal = {
        Federated = var.oidc_provider_arn
      }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:sub" = "system:serviceaccount:kube-system:ebs-csi-controller-sa"
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
        }
      }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# Inference app: read-only on the model bucket. Trusts ai/ai-inference
# by default; override the namespace/SA variables if yours differ.

resource "aws_iam_role" "ai_inference" {
  name = "${var.cluster_name}-ai-inference"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRoleWithWebIdentity"
      Effect = "Allow"
      Principal = {
        Federated = var.oidc_provider_arn
      }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:sub" = "system:serviceaccount:${var.ai_inference_namespace}:${var.ai_inference_service_account}"
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
        }
      }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "ai_inference_s3" {
  name = "${var.cluster_name}-ai-inference-s3-read"
  role = aws_iam_role.ai_inference.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action   = ["s3:GetObject"]
        Effect   = "Allow"
        Resource = "${var.model_bucket_arn}/*"
      },
      {
        Action   = ["s3:ListBucket"]
        Effect   = "Allow"
        Resource = var.model_bucket_arn
      },
    ]
  })
}

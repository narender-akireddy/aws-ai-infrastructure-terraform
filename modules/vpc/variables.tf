variable "name" {
  description = "Name prefix for all VPC resources (also the EKS cluster name, used in subnet tags)"
  type        = string
}

variable "cidr_block" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    # Subnets are carved with cidrsubnet(cidr_block, 8, n), and AWS
    # subnets stop at /28, so the VPC prefix has to leave room: /16
    # (the largest VPC AWS allows) through /20. The address part must
    # be the network address itself — AWS rejects 10.0.0.1/16.
    condition = try(
      can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+/[0-9]+$", var.cidr_block)) &&
      tonumber(split("/", var.cidr_block)[1]) >= 16 &&
      tonumber(split("/", var.cidr_block)[1]) <= 20 &&
      cidrhost(var.cidr_block, 0) == split("/", var.cidr_block)[0],
      false
    )
    error_message = "cidr_block must be an IPv4 network address with a /16 to /20 prefix, e.g. 10.0.0.0/16 (subnets are carved 8 bits narrower and AWS subnets stop at /28)."
  }
}

variable "az_count" {
  description = "Number of availability zones to spread subnets across (EKS needs at least 2)"
  type        = number
  default     = 3

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 4 && var.az_count == floor(var.az_count)
    error_message = "az_count must be a whole number between 2 and 4."
  }
}

variable "single_nat_gateway" {
  description = "Use one shared NAT gateway instead of one per AZ. Cheaper for dev; set false for production HA."
  type        = bool
  default     = true
}

variable "flow_log_retention_days" {
  description = "Days to keep VPC flow logs in CloudWatch. 30 is plenty for dev debugging; production/compliance setups often need 90+."
  type        = number
  default     = 30

  validation {
    # CloudWatch only accepts this fixed set of retention values.
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.flow_log_retention_days)
    error_message = "flow_log_retention_days must be a CloudWatch-supported value (1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, ...)."
  }
}

variable "flow_log_traffic_type" {
  description = "Which traffic the VPC flow log captures. ALL is the debugging default; REJECT keeps only denied traffic (cheaper, quieter) once the network is stable."
  type        = string
  default     = "ALL"

  validation {
    condition     = contains(["ACCEPT", "REJECT", "ALL"], var.flow_log_traffic_type)
    error_message = "flow_log_traffic_type must be ACCEPT, REJECT, or ALL."
  }
}

variable "flow_log_max_aggregation_interval" {
  description = "Seconds of flow-log records AWS batches into one CloudWatch delivery. 600 (the AWS default) is cheapest; 60 gives near-real-time records when debugging live traffic, at higher delivery volume."
  type        = number
  default     = 600

  validation {
    # The flow-log API only accepts 60 or 600 seconds.
    condition     = contains([60, 600], var.flow_log_max_aggregation_interval)
    error_message = "flow_log_max_aggregation_interval must be 60 or 600."
  }
}

variable "tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default     = {}
}

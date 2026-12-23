variable "region" {
  description = "AWS region. ap-south-1 is Mumbai."
  type        = string
  default     = "ap-south-1"
}

variable "name" {
  description = "Name of the cluster, network and database."
  type        = string
  default     = "hisaab"
}

variable "admin_cidrs" {
  description = "Addresses that may reach the Kubernetes API, for example [\"203.0.113.7/32\"]. No default on purpose."
  type        = list(string)
  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0)) && try(tonumber(split("/", c)[1]) >= 24, false)])
    error_message = "Name your own address or a small network (/24 to /32), never the whole internet."
  }
}

variable "kubernetes_version" {
  description = "Same version as the local kind cluster."
  type        = string
  default     = "1.35"
}

variable "node_type" {
  description = "Machine type of the nodes. The t4g family is ARM: cheaper, and the app's image supports it."
  type        = string
  default     = "t4g.medium"
}

variable "node_count" {
  description = "How many nodes."
  type        = number
  default     = 2
  validation {
    condition     = var.node_count >= 2 && var.node_count <= 4
    error_message = "2 to 4: one node cannot survive a loss, and more only costs money here."
  }
}

variable "temporary" {
  description = "true: made for a day and deleted, so the database goes without a last copy. false: the database is protected from deletion and has a standby."
  type        = bool
  default     = true
}

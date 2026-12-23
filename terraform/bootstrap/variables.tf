variable "region" {
  description = "AWS region. ap-south-1 is Mumbai."
  type        = string
  default     = "ap-south-1"
}

variable "alert_email" {
  description = "Where the spending warnings go. Given on the command line, never committed."
  type        = string
  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "This is not an e-mail address."
  }
}

variable "monthly_budget_usd" {
  description = "Warnings are sent at 20, 50 and 100 percent of this amount."
  type        = number
  default     = 10
  validation {
    condition     = var.monthly_budget_usd > 0
    error_message = "The budget must be more than 0."
  }
}

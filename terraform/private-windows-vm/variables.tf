# ---------------------------------------------------------------------------
# General
# ---------------------------------------------------------------------------
variable "subscription_id" {
  description = "Azure subscription ID. Leave null to use the ARM_SUBSCRIPTION_ID environment variable."
  type        = string
  default     = null
}

variable "enable_deployment" {
  description = "Safety switch. When false, Terraform plans zero resources."
  type        = bool
  default     = false
}

variable "environment" {
  description = "Deployment environment."
  type        = string

  validation {
    condition     = contains(["dev", "uat", "prod"], var.environment)
    error_message = "environment must be one of: dev, uat, prod."
  }
}

variable "workload" {
  description = "Short workload name used in resource names and tags (2-12 lowercase alphanumerics)."
  type        = string
  default     = "winvm"

  validation {
    condition     = can(regex("^[a-z0-9]{2,12}$", var.workload))
    error_message = "workload must be 2-12 lowercase letters or digits."
  }
}

variable "location" {
  description = "Azure region (used when creating the resource group)."
  type        = string
  default     = "westeurope"
}

variable "tags" {
  description = "Extra tags merged over the defaults."
  type        = map(string)
  default     = {}
}

# ---------------------------------------------------------------------------
# Resource group
# ---------------------------------------------------------------------------
variable "create_resource_group" {
  description = "Create the resource group (true) or use an existing one (false)."
  type        = bool
  default     = true
}

variable "resource_group_name" {
  description = "Name of the resource group to create or reuse."
  type        = string
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
variable "create_network" {
  description = "Create a new VNet/subnet (true) or attach to an existing subnet (false)."
  type        = bool
  default     = true
}

variable "network_resource_group_name" {
  description = "Resource group of an existing VNet, if different from resource_group_name."
  type        = string
  default     = null
}

variable "virtual_network_name" {
  description = "VNet name (created or existing)."
  type        = string
}

variable "subnet_name" {
  description = "Subnet name (created or existing)."
  type        = string
}

variable "vnet_address_space" {
  description = "Address space for a newly created VNet."
  type        = list(string)
  default     = ["10.20.0.0/16"]
}

variable "subnet_address_prefixes" {
  description = "Address prefix(es) for a newly created subnet."
  type        = list(string)
  default     = ["10.20.1.0/24"]
}

variable "create_nat_gateway" {
  description = "When creating a network, add a NAT gateway for outbound internet."
  type        = bool
  default     = true
}

variable "private_ip_address" {
  description = "Static private IP for the NIC. Null = dynamic allocation."
  type        = string
  default     = null
}

variable "rdp_source_address_prefixes" {
  description = "CIDRs allowed to RDP (3389). Empty = no RDP rule."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for p in var.rdp_source_address_prefixes : can(cidrhost(p, 0)) && p != "0.0.0.0/0"])
    error_message = "Each RDP source must be a valid CIDR and must not be 0.0.0.0/0."
  }
}

variable "winrm_source_address_prefixes" {
  description = "CIDRs allowed to reach WinRM HTTPS (5986), e.g. the Ansible control node. Empty = no rule."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for p in var.winrm_source_address_prefixes : can(cidrhost(p, 0)) && p != "0.0.0.0/0"])
    error_message = "Each WinRM source must be a valid CIDR and must not be 0.0.0.0/0."
  }
}

# ---------------------------------------------------------------------------
# Virtual machine
# ---------------------------------------------------------------------------
variable "vm_name" {
  description = "Azure resource name of the VM."
  type        = string
}

variable "computer_name" {
  description = "Windows hostname (NetBIOS: max 15 chars, letters/digits/hyphens)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9-]{1,15}$", var.computer_name)) && !can(regex("^[0-9]+$", var.computer_name))
    error_message = "computer_name must be 1-15 letters, digits or hyphens and not purely numeric."
  }
}

variable "vm_size" {
  description = "VM SKU. Must support Gen2 / Trusted Launch."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "zone" {
  description = "Availability zone (\"1\", \"2\", \"3\") or null."
  type        = string
  default     = null
}

variable "admin_username" {
  description = "Local administrator username."
  type        = string
  default     = "localadmin"

  validation {
    condition     = !contains(["administrator", "admin", "user", "user1", "test", "root", "guest", "owner"], lower(var.admin_username))
    error_message = "admin_username cannot be a reserved Azure name such as admin or administrator."
  }
}

variable "admin_password" {
  description = "Local administrator password. Null = generate a random one."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = try(length(var.admin_password) >= 12, true)
    error_message = "admin_password must be at least 12 characters."
  }
}

variable "os_disk_storage_account_type" {
  description = "OS disk SKU."
  type        = string
  default     = "StandardSSD_LRS"

  validation {
    condition     = contains(["Standard_LRS", "StandardSSD_LRS", "Premium_LRS", "StandardSSD_ZRS", "Premium_ZRS"], var.os_disk_storage_account_type)
    error_message = "Unsupported OS disk storage type."
  }
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB."
  type        = number
  default     = 128
}

variable "source_image" {
  description = "Marketplace image for the VM."
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  default = {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-azure-edition"
    version   = "latest"
  }
}

variable "enable_winrm_https" {
  description = "Run a bootstrap extension that enables a WinRM HTTPS listener for Ansible."
  type        = bool
  default     = true
}

variable "auto_shutdown_time" {
  description = "Daily shutdown time in HHmm (e.g. \"1900\"). Null disables auto-shutdown."
  type        = string
  default     = "1900"

  validation {
    condition     = var.auto_shutdown_time == null || can(regex("^([01][0-9]|2[0-3])[0-5][0-9]$", var.auto_shutdown_time))
    error_message = "auto_shutdown_time must be HHmm, e.g. 1900."
  }
}

variable "auto_shutdown_timezone" {
  description = "Windows time zone ID for the shutdown schedule."
  type        = string
  default     = "UTC"
}

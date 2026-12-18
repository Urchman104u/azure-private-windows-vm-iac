variable "name_prefix" {
  description = "Prefix used to name supporting resources (e.g. NAT gateway)."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group that will contain the network resources."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "virtual_network_name" {
  description = "Name of the virtual network."
  type        = string
}

variable "address_space" {
  description = "Address space(s) for the virtual network."
  type        = list(string)
}

variable "subnet_name" {
  description = "Name of the workload subnet."
  type        = string
}

variable "subnet_address_prefixes" {
  description = "Address prefix(es) for the workload subnet."
  type        = list(string)
}

variable "create_nat_gateway" {
  description = "Create a NAT gateway so private VMs have outbound internet access."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}

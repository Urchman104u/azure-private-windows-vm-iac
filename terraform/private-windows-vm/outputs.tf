output "deployment_enabled" {
  description = "Whether the safety switch allowed resources to be created."
  value       = var.enable_deployment
}

output "resource_group_name" {
  description = "Resource group containing the VM."
  value       = local.resource_group_name
}

output "vm_id" {
  description = "Resource ID of the virtual machine."
  value       = one(azurerm_windows_virtual_machine.this[*].id)
}

output "vm_name" {
  description = "Name of the virtual machine."
  value       = one(azurerm_windows_virtual_machine.this[*].name)
}

output "vm_principal_id" {
  description = "Object ID of the VM's system-assigned managed identity."
  value       = one(azurerm_windows_virtual_machine.this[*].identity[0].principal_id)
}

output "private_ip_address" {
  description = "Private IP address of the VM."
  value       = one(azurerm_network_interface.vm[*].private_ip_address)
}

output "admin_username" {
  description = "Local administrator username."
  value       = var.admin_username
}

output "admin_password" {
  description = "Local administrator password (sensitive – use: terraform output -raw admin_password)."
  value       = local.admin_password
  sensitive   = true
}

output "nat_gateway_public_ip" {
  description = "Outbound public IP when a NAT gateway is created."
  value       = one(module.network[*].nat_gateway_public_ip)
}

output "ansible_inventory_line" {
  description = "Ready-to-paste line for the Ansible inventory."
  value       = var.enable_deployment ? "${var.computer_name} ansible_host=${one(azurerm_network_interface.vm[*].private_ip_address)}" : null
}

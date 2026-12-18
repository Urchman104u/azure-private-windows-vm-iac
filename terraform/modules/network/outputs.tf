output "virtual_network_id" {
  description = "Resource ID of the virtual network."
  value       = azurerm_virtual_network.this.id
}

output "subnet_id" {
  description = "Resource ID of the workload subnet."
  value       = azurerm_subnet.this.id
}

output "nat_gateway_public_ip" {
  description = "Egress public IP of the NAT gateway (null when not created)."
  value       = one(azurerm_public_ip.nat[*].ip_address)
}

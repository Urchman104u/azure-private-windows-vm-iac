# Safety switch: nothing is created until this is set to true.
enable_deployment = false

# subscription_id is intentionally omitted – export ARM_SUBSCRIPTION_ID instead.

environment = "dev"
workload    = "winvm"
location    = "westeurope"

create_resource_group = true
resource_group_name   = "rg-winvm-dev"

create_network          = true
virtual_network_name    = "vnet-winvm-dev"
subnet_name             = "snet-winvm-dev"
vnet_address_space      = ["10.20.0.0/16"]
subnet_address_prefixes = ["10.20.1.0/24"]
create_nat_gateway      = true

vm_name        = "vm-winvm-dev-01"
computer_name  = "WINVMDEV01"
vm_size        = "Standard_D2s_v5"
admin_username = "localadmin"

# Keep these empty until approved source networks are known.
# Example: ["10.20.2.0/24"] for a jump-box subnet, or ["203.0.113.10/32"].
rdp_source_address_prefixes   = []
winrm_source_address_prefixes = []

auto_shutdown_time     = "1900"
auto_shutdown_timezone = "UTC"

tags = {
  Owner   = "your-name"
  Purpose = "portfolio-demo"
}

# network module

Creates a virtual network, one workload subnet and (optionally) a NAT gateway for outbound internet access from private VMs.

## Usage

```hcl
module "network" {
  source = "../modules/network"

  name_prefix             = "winvm-dev"
  resource_group_name     = "rg-winvm-dev"
  location                = "westeurope"
  virtual_network_name    = "vnet-winvm-dev"
  address_space           = ["10.20.0.0/16"]
  subnet_name             = "snet-winvm-dev"
  subnet_address_prefixes = ["10.20.1.0/24"]
  create_nat_gateway      = true
}
```

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| address_space | Address space(s) for the virtual network. | `list(string)` | n/a | yes |
| location | Azure region. | `string` | n/a | yes |
| name_prefix | Prefix used to name supporting resources (e.g. NAT gateway). | `string` | n/a | yes |
| resource_group_name | Resource group that will contain the network resources. | `string` | n/a | yes |
| subnet_address_prefixes | Address prefix(es) for the workload subnet. | `list(string)` | n/a | yes |
| subnet_name | Name of the workload subnet. | `string` | n/a | yes |
| virtual_network_name | Name of the virtual network. | `string` | n/a | yes |
| create_nat_gateway | Create a NAT gateway so private VMs have outbound internet access. | `bool` | `true` | no |
| tags | Tags applied to every resource. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| nat_gateway_public_ip | Egress public IP of the NAT gateway (null when not created). |
| subnet_id | Resource ID of the workload subnet. |
| virtual_network_id | Resource ID of the virtual network. |
<!-- END_TF_DOCS -->

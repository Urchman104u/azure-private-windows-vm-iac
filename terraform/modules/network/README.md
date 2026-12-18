# network module

Creates a virtual network, one workload subnet and (optionally) a NAT gateway for outbound internet access.

| Input | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | string | – | Prefix for supporting resources |
| `resource_group_name` | string | – | Target resource group |
| `location` | string | – | Azure region |
| `virtual_network_name` | string | – | VNet name |
| `address_space` | list(string) | – | VNet CIDR(s) |
| `subnet_name` | string | – | Subnet name |
| `subnet_address_prefixes` | list(string) | – | Subnet CIDR(s) |
| `create_nat_gateway` | bool | `true` | Add NAT gateway egress |
| `tags` | map(string) | `{}` | Tags |

| Output | Description |
|---|---|
| `virtual_network_id` | VNet resource ID |
| `subnet_id` | Subnet resource ID |
| `nat_gateway_public_ip` | Egress IP (or null) |

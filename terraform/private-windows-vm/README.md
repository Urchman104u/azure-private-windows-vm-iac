# private-windows-vm (root module)

Deploys a private Windows Server VM and the minimum supporting resources.

## Resources (when `enable_deployment = true`)

| Resource | Condition |
|---|---|
| Resource group | `create_resource_group = true` (else looked up) |
| VNet + subnet (+ NAT gateway) via `../modules/network` | `create_network = true` (else existing subnet looked up) |
| NSG + rules (RDP 3389, WinRM 5986, deny VNet inbound) | RDP/WinRM rules only when their CIDR lists are non-empty |
| NIC (private IP only) + NSG association | always |
| Random admin password | when `admin_password` is null |
| Windows VM (Trusted Launch, managed identity, boot diagnostics) | always |
| CustomScript extension enabling WinRM HTTPS | `enable_winrm_https = true` |
| Daily auto-shutdown schedule | `auto_shutdown_time != null` |

## Usage

```bash
export ARM_SUBSCRIPTION_ID="<subscription-id>"
terraform init
terraform plan  -var-file=env/dev.tfvars    # 0 to add while enable_deployment = false
# set enable_deployment = true, then:
terraform apply -var-file=env/dev.tfvars
terraform output ansible_inventory_line
terraform output -raw admin_password
```

## Adding an environment

Copy `env/dev.tfvars` to `env/uat.tfvars`, change `environment`, names and CIDRs, and use a separate state key (`backend-config/uat.azurerm.tfbackend`).

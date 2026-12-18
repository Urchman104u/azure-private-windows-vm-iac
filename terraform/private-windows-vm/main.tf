terraform {
  required_version = ">= 1.13.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # Local state by default so the project runs out of the box.
  # For team use, uncomment and run:
  #   terraform init -backend-config=backend-config/dev.azurerm.tfbackend
  # backend "azurerm" {}
}

provider "azurerm" {
  # Null = fall back to the ARM_SUBSCRIPTION_ID environment variable.
  subscription_id = var.subscription_id

  # Do not try to register Azure resource providers (least-privilege friendly).
  resource_provider_registrations = "none"

  features {}
}

# ---------------------------------------------------------------------------
# Locals
# ---------------------------------------------------------------------------
locals {
  # Master safety switch: every resource/data source is counted off this.
  deploy = var.enable_deployment

  name_prefix = "${var.workload}-${var.environment}"

  tags = merge(
    {
      Environment = var.environment
      ManagedBy   = "Terraform"
      Workload    = var.workload
    },
    var.tags,
  )

  resource_group_name = var.create_resource_group ? one(azurerm_resource_group.this[*].name) : one(data.azurerm_resource_group.existing[*].name)
  location            = var.create_resource_group ? var.location : one(data.azurerm_resource_group.existing[*].location)

  subnet_id = var.create_network ? one(module.network[*].subnet_id) : one(data.azurerm_subnet.existing[*].id)

  admin_password = var.admin_password != null ? var.admin_password : one(random_password.admin[*].result)

  # PowerShell -EncodedCommand expects UTF-16LE base64.
  winrm_bootstrap_command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand ${textencodebase64(file("${path.module}/scripts/enable-winrm-https.ps1"), "UTF-16LE")}"
}

# ---------------------------------------------------------------------------
# Resource group: create new OR look up existing
# ---------------------------------------------------------------------------
resource "azurerm_resource_group" "this" {
  count = local.deploy && var.create_resource_group ? 1 : 0

  name     = var.resource_group_name
  location = var.location
  tags     = local.tags
}

data "azurerm_resource_group" "existing" {
  count = local.deploy && !var.create_resource_group ? 1 : 0

  name = var.resource_group_name
}

# ---------------------------------------------------------------------------
# Network: create new (module) OR look up existing subnet
# ---------------------------------------------------------------------------
module "network" {
  source = "../modules/network"
  count  = local.deploy && var.create_network ? 1 : 0

  name_prefix             = local.name_prefix
  resource_group_name     = local.resource_group_name
  location                = local.location
  virtual_network_name    = var.virtual_network_name
  address_space           = var.vnet_address_space
  subnet_name             = var.subnet_name
  subnet_address_prefixes = var.subnet_address_prefixes
  create_nat_gateway      = var.create_nat_gateway
  tags                    = local.tags
}

data "azurerm_subnet" "existing" {
  count = local.deploy && !var.create_network ? 1 : 0

  name                 = var.subnet_name
  virtual_network_name = var.virtual_network_name
  resource_group_name  = coalesce(var.network_resource_group_name, var.resource_group_name)
}

# ---------------------------------------------------------------------------
# Network security group (attached to the VM NIC)
# ---------------------------------------------------------------------------
resource "azurerm_network_security_group" "vm" {
  count = local.deploy ? 1 : 0

  name                = "nsg-${var.vm_name}"
  resource_group_name = local.resource_group_name
  location            = local.location
  tags                = local.tags
}

resource "azurerm_network_security_rule" "rdp" {
  count = local.deploy && length(var.rdp_source_address_prefixes) > 0 ? 1 : 0

  name                        = "Allow-RDP-From-Approved"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "3389"
  source_address_prefixes     = var.rdp_source_address_prefixes
  destination_address_prefix  = "*"
  resource_group_name         = local.resource_group_name
  network_security_group_name = azurerm_network_security_group.vm[0].name
}

resource "azurerm_network_security_rule" "winrm_https" {
  count = local.deploy && length(var.winrm_source_address_prefixes) > 0 ? 1 : 0

  name                        = "Allow-WinRM-HTTPS-From-Approved"
  priority                    = 110
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "5986"
  source_address_prefixes     = var.winrm_source_address_prefixes
  destination_address_prefix  = "*"
  resource_group_name         = local.resource_group_name
  network_security_group_name = azurerm_network_security_group.vm[0].name
}

# Azure's default rule 65000 allows all VNet-to-VNet traffic. This explicit
# deny overrides it so only the approved CIDRs above can reach the VM.
resource "azurerm_network_security_rule" "deny_vnet_inbound" {
  count = local.deploy ? 1 : 0

  name                        = "Deny-VNet-Inbound"
  priority                    = 4000
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "VirtualNetwork"
  destination_address_prefix  = "*"
  resource_group_name         = local.resource_group_name
  network_security_group_name = azurerm_network_security_group.vm[0].name
}

# ---------------------------------------------------------------------------
# NIC – private IP only (no public IP resource exists in this project)
# ---------------------------------------------------------------------------
resource "azurerm_network_interface" "vm" {
  count = local.deploy ? 1 : 0

  name                = "nic-${var.vm_name}"
  resource_group_name = local.resource_group_name
  location            = local.location
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = local.subnet_id
    private_ip_address_allocation = var.private_ip_address == null ? "Dynamic" : "Static"
    private_ip_address            = var.private_ip_address
  }
}

resource "azurerm_network_interface_security_group_association" "vm" {
  count = local.deploy ? 1 : 0

  network_interface_id      = azurerm_network_interface.vm[0].id
  network_security_group_id = azurerm_network_security_group.vm[0].id
}

# ---------------------------------------------------------------------------
# Admin credential – generated unless one is supplied
# ---------------------------------------------------------------------------
resource "random_password" "admin" {
  count = local.deploy && var.admin_password == null ? 1 : 0

  length           = 24
  special          = true
  override_special = "!@#%*-_=+"
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
}

# ---------------------------------------------------------------------------
# Windows virtual machine
# ---------------------------------------------------------------------------
resource "azurerm_windows_virtual_machine" "this" {
  count = local.deploy ? 1 : 0

  name                = var.vm_name
  computer_name       = var.computer_name
  resource_group_name = local.resource_group_name
  location            = local.location
  size                = var.vm_size
  zone                = var.zone

  admin_username = var.admin_username
  admin_password = local.admin_password

  network_interface_ids = [azurerm_network_interface.vm[0].id]

  provision_vm_agent = true

  # Trusted Launch
  secure_boot_enabled = true
  vtpm_enabled        = true

  os_disk {
    name                 = "osdisk-${var.vm_name}"
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_storage_account_type
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = var.source_image.publisher
    offer     = var.source_image.offer
    sku       = var.source_image.sku
    version   = var.source_image.version
  }

  identity {
    type = "SystemAssigned"
  }

  # Managed storage account for boot diagnostics / serial console.
  boot_diagnostics {}

  tags = local.tags

  depends_on = [azurerm_network_interface_security_group_association.vm]
}

# ---------------------------------------------------------------------------
# Bootstrap: enable WinRM over HTTPS so Ansible can connect
# ---------------------------------------------------------------------------
resource "azurerm_virtual_machine_extension" "winrm_https" {
  count = local.deploy && var.enable_winrm_https ? 1 : 0

  name                       = "enable-winrm-https"
  virtual_machine_id         = azurerm_windows_virtual_machine.this[0].id
  publisher                  = "Microsoft.Compute"
  type                       = "CustomScriptExtension"
  type_handler_version       = "1.10"
  auto_upgrade_minor_version = true

  # protected_settings are encrypted and never shown in plan output.
  protected_settings = jsonencode({
    commandToExecute = local.winrm_bootstrap_command
  })

  tags = local.tags
}

# ---------------------------------------------------------------------------
# Cost control: daily auto-shutdown
# ---------------------------------------------------------------------------
resource "azurerm_dev_test_global_vm_shutdown_schedule" "this" {
  count = local.deploy && var.auto_shutdown_time != null ? 1 : 0

  virtual_machine_id    = azurerm_windows_virtual_machine.this[0].id
  location              = local.location
  enabled               = true
  daily_recurrence_time = var.auto_shutdown_time
  timezone              = var.auto_shutdown_timezone

  notification_settings {
    enabled = false
  }

  tags = local.tags
}

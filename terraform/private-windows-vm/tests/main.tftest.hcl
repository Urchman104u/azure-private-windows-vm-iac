# Unit tests for the root module.
# Providers are mocked, so these run offline with no Azure credentials:
#   terraform init -backend=false && terraform test

# Data sources return random strings by default; give the ones we read
# realistic values so the provider's ID parsing accepts them.
mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network-shared/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-test"
    }
  }

  mock_data "azurerm_resource_group" {
    defaults = {
      location = "westeurope"
    }
  }
}

mock_provider "random" {}

variables {
  enable_deployment    = true
  environment          = "dev"
  resource_group_name  = "rg-test"
  virtual_network_name = "vnet-test"
  subnet_name          = "snet-test"
  vm_name              = "vm-test-01"
  computer_name        = "VMTEST01"
}

# ---------------------------------------------------------------------------
# Safety switch
# ---------------------------------------------------------------------------
run "safety_switch_off_creates_nothing" {
  command = plan

  variables {
    enable_deployment = false
  }

  assert {
    condition     = length(azurerm_windows_virtual_machine.this) == 0
    error_message = "No VM may be planned while enable_deployment = false."
  }

  assert {
    condition     = length(azurerm_resource_group.this) == 0 && length(module.network) == 0
    error_message = "No resource group or network may be planned while enable_deployment = false."
  }
}

# ---------------------------------------------------------------------------
# Default full deployment
# ---------------------------------------------------------------------------
run "full_deployment_defaults" {
  command = plan

  assert {
    condition     = length(azurerm_windows_virtual_machine.this) == 1
    error_message = "Exactly one VM should be planned."
  }

  assert {
    condition     = length(azurerm_resource_group.this) == 1 && length(module.network) == 1
    error_message = "Resource group and network should be created by default."
  }

  assert {
    condition     = azurerm_windows_virtual_machine.this[0].secure_boot_enabled && azurerm_windows_virtual_machine.this[0].vtpm_enabled
    error_message = "Trusted Launch (Secure Boot + vTPM) must be enabled."
  }

  assert {
    condition     = azurerm_windows_virtual_machine.this[0].tags["ManagedBy"] == "Terraform"
    error_message = "Default tags must be applied."
  }

  assert {
    condition     = azurerm_network_interface.vm[0].ip_configuration[0].private_ip_address_allocation == "Dynamic"
    error_message = "NIC should use dynamic private IP when none is supplied."
  }

  assert {
    condition     = length(azurerm_network_security_rule.rdp) == 0 && length(azurerm_network_security_rule.winrm_https) == 0
    error_message = "No inbound allow rules may exist when no source CIDRs are approved."
  }

  assert {
    condition     = length(azurerm_network_security_rule.deny_vnet_inbound) == 1
    error_message = "The VNet-wide inbound deny rule must always be present."
  }

  assert {
    condition     = length(random_password.admin) == 1
    error_message = "A password should be generated when none is supplied."
  }

  assert {
    condition     = length(azurerm_dev_test_global_vm_shutdown_schedule.this) == 1
    error_message = "Auto-shutdown should be enabled by default."
  }
}

# ---------------------------------------------------------------------------
# Optional behaviour
# ---------------------------------------------------------------------------
run "approved_cidrs_create_allow_rules" {
  command = plan

  variables {
    rdp_source_address_prefixes   = ["10.20.2.0/24"]
    winrm_source_address_prefixes = ["10.20.2.10/32"]
  }

  assert {
    condition     = length(azurerm_network_security_rule.rdp) == 1 && length(azurerm_network_security_rule.winrm_https) == 1
    error_message = "Allow rules should be created when source CIDRs are supplied."
  }
}

run "reuse_existing_network_and_resource_group" {
  command = plan

  variables {
    create_resource_group       = false
    create_network              = false
    network_resource_group_name = "rg-network-shared"
  }

  assert {
    condition     = length(azurerm_resource_group.this) == 0 && length(module.network) == 0
    error_message = "Nothing should be created for RG/network when reusing existing ones."
  }

  assert {
    condition     = length(data.azurerm_resource_group.existing) == 1 && length(data.azurerm_subnet.existing) == 1
    error_message = "Existing RG and subnet should be looked up."
  }
}

run "supplied_password_skips_generation" {
  command = plan

  variables {
    admin_password = "Sup3r-Secret-Passw0rd!"
  }

  assert {
    condition     = length(random_password.admin) == 0
    error_message = "No password should be generated when one is supplied."
  }
}

run "auto_shutdown_can_be_disabled" {
  command = plan

  variables {
    auto_shutdown_time = null
  }

  assert {
    condition     = length(azurerm_dev_test_global_vm_shutdown_schedule.this) == 0
    error_message = "Auto-shutdown should be absent when auto_shutdown_time is null."
  }
}

# ---------------------------------------------------------------------------
# Input validation (guard rails)
# ---------------------------------------------------------------------------
run "rejects_rdp_open_to_internet" {
  command = plan

  variables {
    rdp_source_address_prefixes = ["0.0.0.0/0"]
  }

  expect_failures = [var.rdp_source_address_prefixes]
}

run "rejects_invalid_cidr" {
  command = plan

  variables {
    winrm_source_address_prefixes = ["not-a-cidr"]
  }

  expect_failures = [var.winrm_source_address_prefixes]
}

run "rejects_long_computer_name" {
  command = plan

  variables {
    computer_name = "THIS-NAME-IS-TOO-LONG"
  }

  expect_failures = [var.computer_name]
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "rejects_reserved_admin_username" {
  command = plan

  variables {
    admin_username = "admin"
  }

  expect_failures = [var.admin_username]
}

run "rejects_short_password" {
  command = plan

  variables {
    admin_password = "short"
  }

  expect_failures = [var.admin_password]
}

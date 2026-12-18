# Project Breakdown – Azure Private Windows VM (Terraform + Ansible)

This guide explains what the project does, how each part works, and the design choices behind it. Use it to walk someone through the code or prepare for interview questions.

---

## 1. Elevator pitch (30 seconds)

> "This repo creates a **private Windows Server VM on Azure** with **Terraform** and then sets it up with **Ansible**. The VM has no public IP. Access is locked to approved IP ranges, and the OS uses Trusted Launch. A small bootstrap script turns on **WinRM over HTTPS** so Ansible can connect right after provisioning. A reusable Ansible role then installs **Java 21**, sets `JAVA_HOME` and `PATH`, checks the installed version, and can **roll the change back** with a single flag. A **safety switch** means nothing is deployed until you turn it on on purpose. CI checks formatting, validates the Terraform, and lints the Ansible on every push."

---

## 2. Architecture

![Architecture](images/architecture.svg)


```
                    ┌──────────────────────────── Azure subscription ───────────────────────────┐
                    │  Resource group (created or existing)                                     │
                    │                                                                           │
                    │  VNet 10.20.0.0/16 (created or existing)                                  │
                    │   └─ Subnet 10.20.1.0/24 ──── NAT gateway ──── Public IP (egress only) ──►│ Internet
                    │        │                                                                  │ (JDK download)
                    │        └─ NIC (private IP only)                                           │
                    │             ├─ NSG: allow 3389 / 5986 from approved CIDRs; deny VNet inbound│
                    │             └─ Windows Server 2022 VM                                     │
                    │                  ├─ Trusted Launch (Secure Boot + vTPM)                   │
                    │                  ├─ System-assigned managed identity                      │
                    │                  ├─ Boot diagnostics (managed)                            │
                    │                  ├─ CustomScript extension → WinRM HTTPS listener         │
                    │                  └─ Daily auto-shutdown                                   │
                    └───────────────────────────────────────────────────────────────────────────┘
                                ▲ WinRM HTTPS 5986 (NTLM)
                                │
                   Ansible control node (VPN / jump box / runner inside VNet)
                      └─ ansible-windows-config.yml → role java_21_config
```

**Two-stage model:**

1. **Provisioning (Terraform):** builds the infrastructure. It is declarative and keeps track of everything in state.
2. **Configuration (Ansible):** sets up what runs inside the OS. It is procedural but idempotent, and it works over the network.

Keeping these stages apart is a common best practice. Terraform handles cloud resources, and Ansible handles software and OS settings. Each tool can be run again on its own.

---

## 3. Repository layout

| Path | Role |
|---|---|
| `README.md` | Overview and quick start |
| `.gitignore` | Keeps state, real backend configs, secrets and IDE files out of git |
| `.github/workflows/ci.yml` | CI: `terraform fmt`, `terraform validate`, Ansible syntax check and lint |
| `terraform/modules/network/` | Reusable module for the VNet, subnet and optional NAT gateway |
| `terraform/private-windows-vm/main.tf` | Root module: providers, locals and all resources |
| `terraform/private-windows-vm/variables.tf` | Typed, validated inputs |
| `terraform/private-windows-vm/outputs.tf` | Values used by people and by Ansible |
| `terraform/private-windows-vm/env/dev.tfvars` | Values for each environment |
| `terraform/private-windows-vm/backend-config/*.example` | Template for remote state in Azure Blob |
| `terraform/private-windows-vm/scripts/enable-winrm-https.ps1` | Bootstrap script run inside the VM |
| `terraform/private-windows-vm/ansible/` | Everything Ansible needs: config, inventories, vars, playbook and role |
| `terraform/private-windows-vm/tests/main.tftest.hcl` | Offline unit tests with mocked providers |
| `.github/workflows/terraform-plan.yml` + `docs/OIDC_SETUP.md` | Keyless (OIDC) `terraform plan` against Azure |
| `.tflint.hcl`, `.checkov.yaml`, `.pre-commit-config.yaml`, `.terraform-docs.yml` | Lint, security scan, git hooks and doc generation config |
| `.github/dependabot.yml`, `.gitattributes`, `CHANGELOG.md`, `LICENSE` | Maintenance, line endings, release history, licence |

---

## 4. Terraform walkthrough

### 4.1 `terraform {}` block and providers (`main.tf`)

- `required_version = ">= 1.13.0, < 2.0.0"` sets a minimum version and blocks the next major version, which could bring breaking changes.
- `azurerm ~> 5.16` allows any 5.x version from 5.16 upward but not 6.0. `random ~> 3.7` is used to generate the password.
- The `backend "azurerm" {}` block is **commented out**. State is stored locally by default, so anyone can clone and run the project. For team use, you uncomment it and pass `-backend-config=backend-config/dev.azurerm.tfbackend`. This is called *partial backend configuration*: the code stays the same, and each environment supplies its own storage account and key.
- In the provider:
  - `subscription_id = var.subscription_id`. When this is null, the provider reads `ARM_SUBSCRIPTION_ID`, so no subscription ID is ever committed.
  - `resource_provider_registrations = "none"` stops Terraform from trying to register Azure resource providers. This means the identity running Terraform needs fewer permissions.
  - `features {}` is a required block in the azurerm provider.

### 4.2 Locals

| Local | Why it exists |
|---|---|
| `deploy` | Holds the **safety switch** in one place |
| `name_prefix` | Keeps naming consistent: `<workload>-<env>` |
| `tags` | Merges the default tags (`Environment`, `ManagedBy`, `Workload`) with any tags the user adds |
| `resource_group_name` / `location` | Uses either the **created** resource group or the **existing** one from the data source |
| `subnet_id` | Uses either the subnet from the **network module** or an **existing** subnet |
| `admin_password` | Uses the password you supply or a generated one |
| `winrm_bootstrap_command` | Encodes the PowerShell script as UTF-16LE base64 for `-EncodedCommand`. This avoids escaping problems inside JSON |

`one(resource[*].attr)` is the standard way to read a value from a resource that uses `count`. It returns the value when one instance exists and `null` when none do, so outputs never fail when the switch is off.

### 4.3 The safety switch – `enable_deployment`

Every resource and data source has `count = local.deploy ... ? 1 : 0`. With `enable_deployment = false` (the default):

- `terraform plan` shows **0 to add**, and nothing in Azure is read or changed.
- You can still run `init`, `validate` and `plan` in CI or during a demo with no risk.

**Talking point:** this prevents accidental spending and accidental changes in shared subscriptions. Deploying takes a deliberate code change that someone can review.

### 4.4 Create-or-reuse pattern

| Toggle | `true` | `false` |
|---|---|---|
| `create_resource_group` | `azurerm_resource_group.this` | `data.azurerm_resource_group.existing` |
| `create_network` | `module.network` (VNet, subnet, NAT) | `data.azurerm_subnet.existing` (can be in another resource group via `network_resource_group_name`) |

**Why:** in a company landing zone, networks are usually owned by a platform team and you attach to them. In a personal subscription, you need to create everything yourself. The same code handles both cases.

### 4.5 Network module (`terraform/modules/network`)

- Creates the VNet and one subnet.
- If `create_nat_gateway = true`, it also creates a Standard public IP, a NAT gateway, the public IP association and the subnet association.
- **Why a NAT gateway:** new Azure VNets no longer give VMs *default outbound access*. A VM with no public IP therefore needs an explicit way out to download the JDK. The NAT gateway allows **outbound-only** traffic, so nothing can connect in through it.
- The module is self-contained, with its own `variables.tf`, `outputs.tf` and README. It can be reused for other workloads.

### 4.6 Network security (NSG)

| Rule | Priority | Effect |
|---|---|---|
| `Allow-RDP-From-Approved` | 100 | Allows 3389, created **only** when `rdp_source_address_prefixes` is not empty |
| `Allow-WinRM-HTTPS-From-Approved` | 110 | Allows 5986, created **only** when `winrm_source_address_prefixes` is not empty |
| `Deny-VNet-Inbound` | 4000 | Overrides Azure's built-in rule 65000 (`AllowVnetInBound`), so other machines in the VNet cannot reach the VM unless they are listed |

Input validation **rejects `0.0.0.0/0`** and anything that is not valid CIDR. This blocks the most common security mistake at plan time.

The NSG is attached to the **NIC**, not the subnet. Its scope is this one VM, so it does not affect other workloads in a shared subnet.

### 4.7 NIC and VM

- The NIC has only a private IP. It is dynamic by default and static if `private_ip_address` is set. **The project has no public IP resource for the VM.**
- `azurerm_windows_virtual_machine`:
  - Image: Windows Server 2022 Datacenter Azure Edition (Gen2). You can change it with `source_image`.
  - **Trusted Launch** (`secure_boot_enabled`, `vtpm_enabled`) protects against bootkits and rootkits. It needs a Gen2 image and a VM size that supports it.
  - A **system-assigned managed identity** lets the VM use Key Vault or Storage later without stored credentials.
  - `boot_diagnostics {}` with no storage URI uses managed storage, which enables the serial console and screenshots.
  - `computer_name` is validated against the NetBIOS limit of 15 characters. `admin_username` is checked against names Azure reserves.
  - `depends_on` the NSG association, so the VM is never started without its NSG attached.

### 4.8 Credentials

- If `admin_password` is null, `random_password` generates a 24-character password with at least 2 lowercase letters, 2 uppercase letters, 2 numbers and 2 special characters.
- The password is marked `sensitive`, so it is hidden in plan and apply output. You read it with `terraform output -raw admin_password`.
- **Caveat to mention:** sensitive values are still stored in plain text in the state file. This is why remote state uses a locked-down storage account with Azure AD authentication (`use_azuread_auth = true`). A good next step is to store the password in Key Vault.

### 4.9 WinRM bootstrap extension

The `azurerm_virtual_machine_extension` (CustomScriptExtension) runs `scripts/enable-winrm-https.ps1` once:

1. Creates a self-signed certificate for `CN=<hostname>`, or reuses one that already exists.
2. Creates a WinRM **HTTPS** listener on port 5986 if there isn't one.
3. Opens Windows Firewall for port 5986.
4. Turns off Basic authentication and unencrypted traffic.
5. Restarts WinRM.

The command goes in `protected_settings`, which is encrypted and never shown in the plan. The script is **idempotent**, so running it again changes nothing.

**Why:** Azure Windows images do not include a WinRM HTTPS listener. Without this step, someone would have to RDP in manually before Ansible could connect.

### 4.10 Auto-shutdown

`azurerm_dev_test_global_vm_shutdown_schedule` shuts the VM down every day at `auto_shutdown_time` (default 19:00 UTC). Set it to `null` to turn it off. This is a practical cost control for dev and demo environments.

### 4.11 Variables and validation (`variables.tf`)

Validation catches mistakes **before** anything reaches Azure:

| Variable | Validation |
|---|---|
| `environment` | Must be `dev`, `uat` or `prod` |
| `workload` | 2–12 lowercase letters or digits (safe in resource names) |
| `computer_name` | 1–15 characters, not only digits |
| `admin_username` | Not a reserved name |
| `admin_password` | At least 12 characters if supplied |
| `rdp/winrm_source_address_prefixes` | Valid CIDR, never `0.0.0.0/0` |
| `os_disk_storage_account_type` | Must be a supported disk type |
| `auto_shutdown_time` | `HHmm` format |

### 4.12 Outputs (`outputs.tf`)

`vm_id`, `vm_name`, `vm_principal_id`, `private_ip_address`, `admin_username`, `admin_password` (sensitive), `nat_gateway_public_ip`, `resource_group_name`, `deployment_enabled` and **`ansible_inventory_line`**. That last one prints a line you can paste straight into `hosts-<env>.ini`, which connects the Terraform stage to the Ansible stage.

### 4.13 Environments and state

- One codebase with a `.tfvars` file per environment (`env/dev.tfvars`, plus `uat` and `prod` copies).
- One state file per environment, using a different `key` in each backend config.
- Typical commands: `terraform plan -var-file=env/uat.tfvars` after `terraform init -backend-config=backend-config/uat.azurerm.tfbackend -reconfigure`.

---

## 5. Ansible walkthrough

### 5.1 Supporting files

| File | Purpose |
|---|---|
| `ansible.cfg` | Default inventory (dev), local `roles_path`, no retry files, YAML output |
| `requirements.yml` | Requires the `ansible.windows` collection (`win_file`, `win_get_url`, `win_package`, `win_environment`, `win_path`, `win_command`, `win_reboot`) |
| `hosts-dev.ini` / `hosts-uat.ini` / `hosts-prod.ini` | One inventory per environment. The `[windows]` group holds connection settings: WinRM, port 5986, HTTPS, NTLM. `env` is set here |
| `vars/vars.yml` | Shared settings: `java_21_config_enabled`, `rollback` |

**Secrets:** `ansible_password` is read from the `WIN_ADMIN_PASSWORD` environment variable, so it is never committed. For production, use Ansible Vault or a Key Vault lookup.

**Variable precedence note:** `vars_files` take priority over inventory variables. That is why `env` lives in the inventory files and **not** in `vars.yml`. Otherwise every environment would report the same value.

**Certificate validation:** the inventory uses `ansible_winrm_server_cert_validation=ignore` because the bootstrap certificate is self-signed. For production, use a CA-issued certificate and set it to `validate`.

### 5.2 Playbook – `ansible-windows-config.yml`

1. `hosts: windows`, with `gather_facts: true`.
2. **`pre_tasks` check that:**
   - the OS family is Windows
   - `env` is defined, not empty and one of dev/uat/prod
   - `rollback` and `java_21_config_enabled` are real booleans
3. **`tasks`** run `include_role: java_21_config` only when `java_21_config_enabled` is true. This works as a **feature flag**, so you can turn the role off for an environment without changing code.

### 5.3 Role – `java_21_config`

Standard role layout:

| Folder | Content |
|---|---|
| `defaults/main.yml` | Lowest-priority, easy-to-override settings: installer URL (Adoptium Temurin 21 MSI), optional SHA-256, download and install paths, MSI features, `JAVA_HOME`, cleanup and reboot toggles, `rollback` |
| `handlers/main.yml` | `Reboot Windows host`. It runs only if notified **and** `java_21_reboot_after_change` is true |
| `meta/main.yml` | Galaxy metadata, supported platforms (Windows 2019/2022/2025), no dependencies |
| `tasks/main.yml` | The logic, described below |

**Task flow**

```
validate rollback ─► validate installer URL
        │
        ├── rollback == false  (block "Install and configure Java 21")
        │     1. create download dir                    [java.directory]
        │     2. download MSI (optional checksum)       [java.download]
        │     3. install MSI (ADDLOCAL, INSTALLDIR)     [java.install]  → notify reboot
        │        creates_path = java.exe  ⇒ idempotent
        │     4. set JAVA_HOME (machine)                [java.env]
        │     5. add bin to machine PATH                [java.env]
        │     6. run java -version, assert "21"         [java.verify]
        │     7. optionally delete MSI                  [java.cleanup]
        │
        └── rollback == true   (block "Roll back Java 21")   [java.rollback]
              1. check whether the MSI is cached; re-download if missing
              2. uninstall the MSI (state: absent)                → notify reboot
              3. remove JAVA_HOME and the PATH entry
              4. delete the download directory
```

**Design points to explain:**

- **Idempotency:** `creates_path`, `force: false` on the download and `state: present/absent` mean a second run reports **no changes**.
- **Verification is built in:** the role runs `java -version` and asserts the result, rather than assuming the install worked. `java -version` writes to *stderr*, which is why the assertion checks `stderr`.
- **Rollback by design:** rollback uses the same variables, so it is predictable. The MSI is re-downloaded if needed because `win_package` reads the MSI's product code to uninstall it cleanly.
- **Tags** let you run part of the role, for example `--tags java.verify` for a quick health check.
- **Supply-chain control:** you can pin `java_21_installer_url` to a specific build and set `java_21_installer_checksum`. You can also point it to an internal mirror or a Storage SAS URL for networks with no internet access.
- Booleans are normalized with `| bool`, so `-e rollback=true` (a string) behaves the same as YAML `true`.

---

## 6. End-to-end run

```bash
# Terraform
export ARM_SUBSCRIPTION_ID=<id>; az login
cd terraform/private-windows-vm
terraform init
terraform plan -var-file=env/dev.tfvars        # 0 to add (switch off)
# edit env/dev.tfvars: enable_deployment = true, winrm_source_address_prefixes = ["<control-node>/32"]
terraform apply -var-file=env/dev.tfvars
terraform output ansible_inventory_line        # paste into ansible/hosts-dev.ini

# Ansible (from a host that can reach the private IP)
export WIN_ADMIN_PASSWORD="$(terraform output -raw admin_password)"
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible -i hosts-dev.ini windows -m ansible.windows.win_ping
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml -e rollback=true   # optional

# Clean up
cd .. && terraform destroy -var-file=env/dev.tfvars
```

**How to reach a private IP** (pick one): a Point-to-Site VPN, Azure Bastion (Standard SKU with native client tunnelling), a small Linux jump box in a peered subnet, or a self-hosted CI runner inside the VNet. Add that source's CIDR to `winrm_source_address_prefixes`.

---

## 7. Quality gates and CI/CD

### 7.1 `ci.yml` (runs on every push to `main` and every pull request)

| Job | Steps | What it proves |
|---|---|---|
| `terraform` | `fmt -check` → `init -backend=false` → `validate` → **`terraform test`** | Code is formatted, valid and behaves as designed |
| `tflint` | `tflint --init` → `tflint --recursive` (terraform recommended preset + azurerm ruleset) | Best practices, invalid VM sizes, unused code |
| `checkov` | Static security scan → SARIF uploaded to the **Security** tab | Security posture. Intentional exceptions are documented in `.checkov.yaml` |
| `ansible` | collections → `--syntax-check` → `ansible-lint` | Playbook and role quality |

Permissions are least-privilege (`contents: read`). Only the Checkov job gets `security-events: write`.

### 7.2 Unit tests: `tests/main.tftest.hcl`

`terraform test` (Terraform 1.7+) runs `plan` against **mocked providers** (`mock_provider "azurerm" {}`), so it needs no Azure account and costs nothing. There are 12 `run` blocks:

| Group | Tests |
|---|---|
| Safety switch | Nothing is planned when `enable_deployment = false` |
| Defaults | 1 VM, RG and network created, Trusted Launch on, tags applied, dynamic IP, no allow rules, deny rule present, password generated, auto-shutdown on |
| Toggles | CIDRs create allow rules; reuse existing RG/subnet (data sources used, nothing created); supplied password skips generation; auto-shutdown off |
| Guard rails (`expect_failures`) | Rejects `0.0.0.0/0`, invalid CIDRs, hostnames over 15 characters, unknown environments, reserved usernames and short passwords |

**Talking point:** "I test the *contract* of the module, meaning what it creates under each input combination and what it refuses. The tests run offline in seconds on every PR."

### 7.3 `terraform-plan.yml`: keyless OIDC plan

- `permissions: id-token: write` lets the job request a GitHub OIDC token. Azure trusts it through a **federated credential** whose subject is `repo:<owner>/<repo>:environment:dev`.
- The job uses `ARM_USE_OIDC=true` with the client, tenant and subscription IDs. **No client secret exists.**
- The identity has only the **Reader** role, so the workflow can plan but never change anything.
- It is opt-in through the repo variable `AZURE_OIDC_ENABLED`, and the plan is published to the run summary.
- Setup steps are in `docs/OIDC_SETUP.md`.

### 7.4 Developer workflow

- **pre-commit** runs fmt, validate, tflint, terraform-docs, whitespace and YAML checks, and private-key detection before every commit.
- **terraform-docs** keeps the input and output tables in the module READMEs in sync with the code.
- **Dependabot** opens weekly PRs for GitHub Actions and provider updates.
- **`.gitattributes`** normalizes line endings to LF, so contributions from Windows and Linux stay consistent.
- **`.terraform.lock.hcl`** is committed so every machine and CI run uses the exact same provider builds.

## 8. Security summary

| Control | Where |
|---|---|
| No public IP on the VM | NIC has a private `ip_configuration` only |
| Inbound access only from listed CIDRs, `0.0.0.0/0` rejected | NSG rules + variable validation |
| VNet-wide inbound denied | `Deny-VNet-Inbound` rule |
| Encrypted management channel | WinRM HTTPS only; Basic auth and unencrypted traffic turned off |
| Trusted Launch | `secure_boot_enabled`, `vtpm_enabled` |
| No committed secrets or subscription IDs | Env vars, `random_password`, sensitive outputs, `.gitignore` |
| Secrets hidden in plan | `protected_settings`, `sensitive = true` |
| Least-privilege Terraform | `resource_provider_registrations = "none"` |
| Deliberate deployment | `enable_deployment` safety switch |

---

## 9. Likely interview questions and answers

**Why Terraform *and* Ansible?**
Terraform manages the lifecycle of cloud resources and keeps state. Ansible is better at configuration inside the OS, at ordered steps and at rollback. Using each for what it does best keeps both simple.

**Why not install Java with a CustomScriptExtension?**
Extensions are run-once and hard to update, verify or roll back. Ansible can run again, is idempotent, supports tags and check mode, and has a clean rollback path.

**How do you avoid drift?**
Run `terraform plan` on a schedule in CI to detect infrastructure drift. Running the Ansible playbook again brings the OS configuration back in line.

**What happens if you run `apply` twice?**
Nothing changes. Terraform compares the code with the state, and the Ansible tasks are idempotent.

**How do you promote to UAT or prod?**
Use the same code with a different `.tfvars` file, backend key and inventory. Changes go through pull requests, and CI must pass before merging.

**Where is state stored, and how is it protected?**
State is local by default. For teams, it goes in an Azure Storage blob with Azure AD authentication, blob versioning and lease-based locking. Access is limited with RBAC.

**What are the limitations?**
The WinRM certificate is self-signed, and the admin password ends up in state. Next steps: store the password in Key Vault, use a CA certificate, add Azure Monitor Agent and Defender for Servers, and run Ansible from CI.

**How do you test Terraform?**
In layers. `fmt` and `validate` catch syntax problems, TFLint and Checkov catch bad practice and security issues, and `terraform test` with mocked providers checks the module's behaviour and guard rails offline. A scheduled integration stage would then apply to a sandbox, run assertions and destroy everything.

**How does CI authenticate to Azure without secrets?**
Through OIDC workload identity federation. GitHub issues a short-lived signed token, and Entra ID trusts it because of a federated credential scoped to this repo and environment. There's no secret to leak or rotate.

**How would you scale to many VMs?**
Change `count = 1` to `for_each` over a map of VM definitions, or move the VM into a module. On the Ansible side, use the `azure.azcollection.azure_rm` dynamic inventory plugin so hosts are discovered by tag.

---

## 10. Glossary

- **IaC:** Infrastructure as Code.
- **State:** Terraform's record of the real resources it manages.
- **Data source:** read-only lookup of an existing resource.
- **Idempotent:** running it again gives the same result with no extra changes.
- **NSG:** Network Security Group, Azure's stateful L3/L4 firewall.
- **NAT gateway:** managed outbound-only internet egress.
- **WinRM:** Windows Remote Management, the protocol Ansible uses to manage Windows.
- **Trusted Launch:** Azure Gen2 VM security with Secure Boot and a virtual TPM.

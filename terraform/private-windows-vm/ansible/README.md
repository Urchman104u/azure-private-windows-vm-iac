# Ansible – Windows configuration

Configures the VM created by Terraform. Connects over **WinRM HTTPS (5986)** using NTLM.

## Run

```bash
pip install ansible-core pywinrm
ansible-galaxy collection install -r requirements.yml

export WIN_ADMIN_PASSWORD="$(cd .. && terraform output -raw admin_password)"

# Connectivity test
ansible -i hosts-dev.ini windows -m ansible.windows.win_ping

# Dry run, then apply
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml --check
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml

# Only some steps
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml --tags java.verify

# Roll back
ansible-playbook -i hosts-dev.ini ansible-windows-config.yml -e rollback=true
```

## Role: java_21_config

| Variable | Default | Purpose |
|---|---|---|
| `java_21_installer_url` | Adoptium Temurin 21 MSI | Download source |
| `java_21_installer_checksum` | `""` | Optional SHA-256 |
| `java_21_download_directory` | `C:\Temp\java21` | MSI cache |
| `java_21_install_dir` | `C:\Program Files\Java\jdk-21` | Install location |
| `java_21_set_java_home` | `true` | Manage `JAVA_HOME` |
| `java_21_cleanup_installer` | `false` | Delete MSI after install |
| `java_21_reboot_after_change` | `false` | Reboot via handler |
| `rollback` | `false` | Uninstall instead of install |

Tags: `java.setup`, `java.directory`, `java.download`, `java.install`, `java.env`, `java.verify`, `java.cleanup`, `java.rollback`.

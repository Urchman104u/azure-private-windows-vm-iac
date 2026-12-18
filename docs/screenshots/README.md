# Screenshots: proof it runs

Capture these once during a real deployment, save them in this folder with the exact filenames below, then `terraform destroy`.

| # | Filename | What to capture |
|---|---|---|
| 1 | `01-terraform-plan-safety-switch.png` | `terraform plan` with `enable_deployment = false` showing **No changes / 0 to add** |
| 2 | `02-terraform-apply.png` | End of `terraform apply` showing **Apply complete! Resources: N added** plus the outputs |
| 3 | `03-azure-portal-vm.png` | The VM overview in the Azure portal: **no public IP**, Trusted Launch, tags |
| 4 | `04-azure-portal-nsg.png` | The NIC's NSG inbound rules (approved CIDRs + Deny-VNet-Inbound) |
| 5 | `05-ansible-first-run.png` | First playbook run: recap with `changed=` > 0 |
| 6 | `06-ansible-second-run.png` | Second run: recap with `changed=0` (**idempotency**) |
| 7 | `07-java-version.png` | `java -version` on the VM showing 21 |
| 8 | `08-ansible-rollback.png` | Run with `-e rollback=true` |
| 9 | `09-ci-green.png` | GitHub Actions run with all jobs passing |

**Before you upload:** crop out or blur subscription IDs, tenant IDs, your email, public IPs and any password.

After you add the files, uncomment the image lines in the main README's **"Proof it runs"** section.

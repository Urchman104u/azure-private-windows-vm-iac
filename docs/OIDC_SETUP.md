# Setting up the `terraform-plan` workflow (GitHub OIDC → Azure)

The `terraform-plan` workflow signs in to Azure with **OpenID Connect workload identity federation**. GitHub issues a short-lived token for each run, and Azure trusts it. **No client secret is stored anywhere.**

The workflow skips itself until you finish these steps, so CI stays green in the meantime.

## 1. Create the identity in Azure (Azure CLI)

```bash
REPO="<your-github-username>/azure-private-windows-vm-iac"
SUB_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)

# App registration + service principal
APP_ID=$(az ad app create --display-name "gh-oidc-azure-private-windows-vm-iac" --query appId -o tsv)
az ad sp create --id "$APP_ID"

# Trust GitHub Actions jobs that run in the "dev" environment of this repo
az ad app federated-credential create --id "$APP_ID" --parameters "{
  \"name\": \"github-env-dev\",
  \"issuer\": \"https://token.actions.githubusercontent.com\",
  \"subject\": \"repo:${REPO}:environment:dev\",
  \"audiences\": [\"api://AzureADTokenExchange\"]
}"

# Least privilege: plan only needs to read
az role assignment create --assignee "$APP_ID" --role Reader --scope "/subscriptions/$SUB_ID"

echo "AZURE_CLIENT_ID=$APP_ID"; echo "AZURE_TENANT_ID=$TENANT_ID"; echo "AZURE_SUBSCRIPTION_ID=$SUB_ID"
```

## 2. Configure GitHub

1. **Settings → Environments → New environment** and name it `dev`.
2. In the `dev` environment, add three **secrets**: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`.
3. **Settings → Secrets and variables → Actions → Variables** and add the repository variable `AZURE_OIDC_ENABLED` = `true`.

## 3. Run it

Go to **Actions → terraform-plan → Run workflow**, or open a pull request that changes `terraform/**`. The plan appears in the run's **Summary** tab.

## Notes

- The plan runs with `enable_deployment=true` and only the **Reader** role, so it can show what *would* be created but can never change anything.
- To apply from CI, create a second federated credential for an environment such as `dev-apply` with **required reviewers**. Grant that identity **Contributor** on one resource group only.

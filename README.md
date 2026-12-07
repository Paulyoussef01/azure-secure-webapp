# Azure Secure Web App — Bicep

A production-style, secure web application on Microsoft Azure, built entirely with **Bicep**
(Infrastructure as Code) and deployed with **GitHub Actions using passwordless OIDC**.
The database has **no public endpoint**. The app reaches it only through a VNet and a Private
Endpoint, and the database password lives in Key Vault, read by a Managed Identity.

> Built as a hands-on portfolio project after earning **AZ-900**, **AZ-104** and **SC-900**.

## Architecture

```mermaid
flowchart LR
    user([User]) -- HTTPS only, TLS 1.2+ --> app

    subgraph Azure["Resource group rg-securewebapp-dev (Azure Policy: allowed locations, budget alerts)"]
        app[App Service<br/>Linux, Python 3.12<br/>System-assigned Managed Identity]

        subgraph vnet["VNet 10.10.0.0/16"]
            snetapp[snet-app 10.10.1.0/24<br/>VNet integration + NSG]
            snetpe[snet-private-endpoints 10.10.2.0/24<br/>NSG: allow 1433 from snet-app only]
            pe[Private Endpoint]
        end

        dns[(Private DNS zone<br/>privatelink.database.windows.net)]
        sql[(Azure SQL Database<br/>public access DISABLED)]
        kv[Key Vault<br/>RBAC mode]
        law[Log Analytics +<br/>Application Insights]
        alerts[Metric alerts<br/>→ email]
    end

    app --> snetapp --> pe --> sql
    snetapp -. name resolution .-> dns
    app -- Managed Identity<br/>Key Vault Secrets User --> kv
    app -. logs / telemetry .-> law
    sql -. diagnostics .-> law
    kv -. audit logs .-> law
    law --- alerts

    gh[GitHub Actions] -- OIDC, no secrets<br/>Website Contributor on the app only --> app
```

## What this project demonstrates

| Area (AZ-104 domain) | Implementation |
|---|---|
| **Identity & governance** | Azure RBAC with least-privilege roles (`Key Vault Secrets User`, `Website Contributor` scoped to one resource), Azure Policy *Allowed locations* assignment, consistent tagging, Entra ID app registration with a federated credential |
| **Networking** | VNet with 2 subnets, subnet delegation, App Service regional VNet integration with route-all, NSGs with explicit allow/deny rules, Private Endpoint, Private DNS zone + VNet link |
| **Compute** | Linux App Service plan, managed identity, health check, HTTPS-only, FTP and basic-auth publishing disabled |
| **Data** | Azure SQL Database with public network access disabled, TLS 1.2 minimum |
| **Security** | Password generated at deploy time, stored only in Key Vault and injected through a Key Vault reference; no secrets in code, app settings, Git or CI/CD |
| **Monitoring** | Log Analytics workspace, workspace-based Application Insights, diagnostic settings on App Service, SQL and Key Vault, metric alerts (HTTP 5xx, SQL DTU) with an action group |
| **Cost management** | Resource-group budget with 50% / 80% / 100%-forecast email alerts, Log Analytics daily cap, cheapest SKUs that still support the design, one-command teardown |
| **DevOps / IaC** | Modular Bicep, linting and build in CI, Checkov security scanning, app deployments via GitHub Actions OIDC |

## Repository layout

```
infra/
  main.bicep                 subscription-scope entry point (creates the resource group)
  main.example.bicepparam    copy to main.local.bicepparam (git-ignored)
  modules/
    governance.bicep         Azure Policy assignment + budget
    network.bicep            VNet, subnets, NSGs, private DNS zone
    monitoring.bicep         Log Analytics, Application Insights, action group
    data.bicep               Azure SQL, private endpoint, diagnostics, DTU alert
    keyvault.bicep           Key Vault, secret, diagnostics
    app.bicep                App Service plan + web app, RBAC, diagnostics, 5xx alert
app/                         Flask app that proves the private path to SQL works
scripts/
  deploy.ps1                 deploy infra + app
  setup-github-oidc.ps1      passwordless GitHub Actions setup
  cleanup.ps1                delete everything and stop billing
.github/workflows/
  infra-ci.yml               lint/build Bicep + Checkov scan
  deploy-app.yml             deploy the app on push to main
```

## Cost (approximate, per month, pay-as-you-go)

| Resource | SKU | ≈ USD / month |
|---|---|---|
| App Service plan | B1 Linux | 13 |
| Azure SQL Database | Basic (5 DTU) | 5 |
| Private Endpoint | 1 endpoint | 7–8 |
| Key Vault, Private DNS, Log Analytics (capped), alerts | — | < 3 |
| **Total** | | **≈ 28 / month (≈ $1 per day)** |

Deploy, test and screenshot it in a day or two, then run `cleanup.ps1`.

## Deploy it yourself

Prerequisites: [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) (Bicep is included) and an Azure subscription.

```powershell
# 1. Sign in
az login

# 2. Configure (set your alert email)
Copy-Item infra/main.example.bicepparam infra/main.local.bicepparam
notepad infra/main.local.bicepparam

# 3. Preview what will be created (nothing is deployed)
./scripts/deploy.ps1 -WhatIf

# 4. Deploy infrastructure + app (about 10-15 minutes)
./scripts/deploy.ps1
```

Open the URL it prints. The page should say **"connected over private endpoint"** and show the SQL
host resolving to a private `10.10.2.x` address.

### Enable GitHub Actions deployments (OIDC)

1. Push this repo to GitHub.
2. Run `./scripts/setup-github-oidc.ps1 -GitHubRepo "<user>/<repo>"`. If the GitHub CLI is
   signed in, it saves the repository secrets for you. Otherwise it prints them to add by hand.
3. Any push to `main` that changes `app/` now deploys automatically.

### Tear down

```powershell
./scripts/cleanup.ps1
```

This deletes the resource group and purges the soft-deleted Key Vault, so you can redeploy later.

## Verify the security controls

| Test | Expected result |
|---|---|
| Web page, "SQL host resolves to" | Private `10.10.2.x` address |
| Connect to the SQL server from your PC (SSMS / `sqlcmd`) | Refused: public network access is disabled |
| Portal → App Service → Environment variables → `SQL_PASSWORD` | "Key Vault Reference" with a green tick; value never shown |
| Try to create a resource in another region inside the RG | Denied by Azure Policy |
| Log Analytics: `AppServiceHTTPLogs \| take 20` | Request logs are flowing |
| Browse to `https://<app>/doesnotexist` repeatedly / stop SQL | Alert email from the action group |

## Screenshots

**SQL has no public access, and the only way in is an approved private endpoint**

![SQL public access disabled, 0 firewall rules](docs/02-sql-public-access-disabled.png)
![Private endpoint connection approved](docs/01-sql-private-endpoint-approved.png)

**The database password is a Key Vault reference, never stored in App Service**

![SQL_PASSWORD resolved from Key Vault](docs/03-app-keyvault-reference.png)

**Least privilege: the app's managed identity can only read secrets in this one vault**

![Key Vault RBAC role assignments](docs/04-keyvault-rbac-least-privilege.png)

**Network segmentation: the app subnet may only reach SQL (1433) in the private-endpoint subnet**

![NSG rules on the app subnet](docs/05-nsg-app-rules.png)
![VNet subnets](docs/06-vnet-subnets.png)

## Lessons learned

_Fill this in as you go: what broke during deployment and how you fixed it. Interviewers love this section._

## Possible improvements

- Replace the SQL admin login with Entra ID authentication using the app's managed identity
- Private endpoint for Key Vault, and Azure Front Door with WAF in front of the app
- Staging deployment slot with swap
- Deploy the infrastructure from GitHub Actions too, with `what-if` on pull requests

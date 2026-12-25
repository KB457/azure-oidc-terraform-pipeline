# Azure Deployments with Terraform, GitHub Actions and OIDC

Infrastructure changes reach Azure only through a reviewed pull request and an approved deployment. No cloud credentials are stored anywhere: GitHub Actions signs in to Azure with short-lived OpenID Connect (OIDC) tokens, and each token is only accepted from one specific branch, pull request or environment.

This repository is a reference implementation of that pattern. It manages a small set of Azure resources with Terraform and tests each security control, with screenshots as the evidence (see [Evidence](#evidence)).

## What it demonstrates

- **No stored secrets.** No client secrets or certificates exist on either identity. Sign-in uses federated credentials.
- **Two identities, least privilege.** Pull requests and the drift check use a read-only identity. Only the production deployment uses the identity that can write.
- **Reviewed changes only.** `main` is protected by a ruleset: pull request required, `plan` check required, no force pushes, no bypass.
- **Approval gate.** Deployments to the `production` environment wait for a reviewer, and the apply step runs the exact plan that was reviewed.
- **Automated checks on every pull request.** Format check, TFLint, Checkov security scan, validate and plan, with the plan posted as a comment.
- **Drift detection.** A weekly job compares Azure with the code and opens an issue if they disagree.
- **Controlled teardown.** Destroy is a manual workflow behind the same approval gate.

## Architecture

![Architecture: GitHub workflows sign in to Microsoft Entra ID with OIDC tokens and receive scoped roles on Azure resources](docs/architecture.png)

The drift check signs in as the read-only identity. Destroy signs in as the deploy identity.

### How a change flows

1. A branch is pushed and a pull request is opened against `main`.
2. **PR checks** run: `terraform fmt -check`, TFLint, Checkov, `init`, `validate`, then `plan` using the read-only identity. The plan is posted as a pull request comment.
3. The ruleset blocks the merge until the required `plan` check passes.
4. After merge, **Deploy** runs. Its `plan` job saves the plan as an encrypted artifact.
5. The `apply` job waits on the `production` environment for approval, then applies that saved plan.
6. Deploy and Destroy share one concurrency group, so only one of them can run at a time.

## Security model

| Control | How it is enforced |
|---|---|
| No credentials stored | Zero client secrets and zero certificates on both app registrations. Each run gets its own short-lived token from GitHub automatically. Nothing is stored, so nothing needs rotating. |
| Tokens only valid from the right place | Federated credentials match an exact subject: `repo:<org>@<org-id>/<repo>@<repo-id>:environment:production`, `...:ref:refs/heads/main` or `...:pull_request`. Any other branch is refused with `AADSTS700213`. |
| Least privilege | `pipeline-deploy`: Contributor on the demo resource group only, and Storage Blob Data Contributor scoped to the state storage account. `pipeline-plan`: Reader on the demo resource group and Storage Blob Data Reader on the state container. |
| State access without keys | The Terraform backend uses Microsoft Entra authentication (`use_azuread_auth`), not storage account keys. Blob versioning is on. |
| Protected `main` | Repository ruleset: pull request required, status check `plan` required, force pushes blocked, deletions restricted, empty bypass list. |
| Approval before apply | `production` environment with a required reviewer and deployments limited to `main`. |
| Reviewed plan is the applied plan | The saved plan file is applied, not a fresh plan. The artifact is encrypted with a passphrase and kept for one day. |
| Read-only default token | Repository default workflow permissions are read-only. Each workflow requests only what it needs (`id-token: write` for sign-in, `pull-requests: write` for the comment, `issues: write` for drift). |
| Insecure code is blocked | Checkov fails the check on findings such as SSH open to the internet (`CKV_AZURE_10`). |
| Identifiers kept out of public output | Tenant, client and subscription IDs are stored as repository secrets. GitHub masks secrets in logs only, so plan text written to comments and run summaries has the subscription ID replaced with `<subscription-id>` before it is posted. |
| Serialised runs | One concurrency group (`deploy`) covers Deploy and Destroy. |

## Workflows

| File | Name | Trigger | Identity | Purpose |
|---|---|---|---|---|
| `.github/workflows/pr.yml` | PR checks | Pull request to `main` | `pipeline-plan` | Format, lint, security scan, validate, plan, plan comment |
| `.github/workflows/apply.yml` | Deploy | Push to `main` | `pipeline-deploy` | Plan, approval, apply the saved plan |
| `.github/workflows/drift.yml` | Drift check | Weekly (Monday 07:00 UTC) and manual | `pipeline-plan` | `plan -detailed-exitcode`; opens an issue when Azure differs from the code |
| `.github/workflows/destroy.yml` | Destroy | Manual, requires typing `destroy` | `pipeline-deploy` | Terraform destroy behind the approval gate |

The drift issue contains only a link to the run, never plan text.

## Repository layout

```
.
├── .github/workflows/
│   ├── pr.yml
│   ├── apply.yml
│   ├── drift.yml
│   └── destroy.yml
├── providers.tf          # azurerm provider and remote state backend
├── main.tf               # resource group lookup and virtual network
├── .terraform.lock.hcl   # committed provider lock file
└── docs/screenshots/     # evidence referenced below
```

Resources carry the tags `project`, `ephemeral`, `expiry` and `managed_by`. The environment is built for testing and torn down afterwards (see [Teardown](#teardown)).

## Evidence

Each control was tested, not just configured. Identifiers are blurred or cropped out of every image.

### Sign-in without secrets

| | |
|---|---|
| App registration with no secrets | ![App registration](docs/screenshots/02-07-app-registration.png) |
| Federated credentials on the deploy identity | ![Deploy identity credentials](docs/screenshots/02-27-deploy-identity-credentials.png) |
| Repository secrets (IDs only, values never shown) | ![Repository secrets](docs/screenshots/02-12-repo-secrets.png) |
| Untrusted branch refused by Azure (`AADSTS700213`) | ![OIDC refused](docs/screenshots/02-35-oidc-refused.png) |

### Least privilege

| | |
|---|---|
| Deploy identity on the demo resource group | ![Deploy role on resource group](docs/screenshots/02-08-role-demo-group.png) |
| Read-only identity: Reader on the resource group | ![Plan identity Reader](docs/screenshots/02-25a-plan-reader-rg.png) |
| Read-only identity: Blob Data Reader on the state container | ![Plan identity Blob Data Reader](docs/screenshots/02-25b-plan-blob-reader-container.png) |
| Pull request plan running as the read-only identity | ![PR plan read-only](docs/screenshots/02-26-pr-plan-readonly.png) |

### Protected `main` and the approval gate

| | |
|---|---|
| Ruleset on `main` | ![Ruleset](docs/screenshots/02-22-ruleset-main.png) |
| Direct push rejected (`GH013`) | ![Direct push rejected](docs/screenshots/02-23-direct-push-rejected.png) |
| Badly formatted change: check fails, merge blocked | ![Merge blocked](docs/screenshots/02-24-merge-blocked.png) |
| Production environment with required reviewer | ![Environment protection](docs/screenshots/02-11-environment-protection.png) |
| Deployment waiting for approval | ![Approval waiting](docs/screenshots/02-18-approval-waiting.png) |
| Approved deployment succeeds | ![Deploy success](docs/screenshots/02-19-deploy-success.png) |

### Checks on every pull request

| | |
|---|---|
| Plan posted as a pull request comment | ![PR plan comment](docs/screenshots/02-17-pr-plan-comment.png) |
| Checkov passing | ![Checkov pass](docs/screenshots/02-28-checkov-pass.png) |
| Checkov blocking SSH open to the internet | ![Checkov blocked](docs/screenshots/02-29-checkov-blocked.png) |
| Same change with the source range restricted: passes | ![Checkov fixed](docs/screenshots/02-30-checkov-fixed.png) |

### Drift detection

| | |
|---|---|
| Clean weekly check | ![Drift clean](docs/screenshots/02-31-drift-clean.png) |
| Tag changed by hand in the portal | ![Manual tag change](docs/screenshots/02-32-manual-tag-change.png) |
| Issue opened automatically | ![Drift issue](docs/screenshots/02-33-drift-issue.png) |
| Plan showing the out-of-band tag | ![Drift plan](docs/screenshots/02-34-drift-plan.png) |

### State and resources

| | |
|---|---|
| Remote state file in blob storage, read with Entra authentication | ![State file](docs/screenshots/02-21-state-file.png) |
| Deployed virtual network with tags | ![Virtual network tags](docs/screenshots/02-20-vnet-in-azure.png) |

## Setting it up

Replace the placeholders with your own values. Do not commit them.

1. **State storage.** Create a resource group and a storage account (Standard, LRS, blob versioning on) with a private container for state.
2. **Workload resource group.** Create the resource group Terraform will manage, with the tags above.
3. **Two app registrations.** Create `pipeline-deploy` and `pipeline-plan`. Do not create a client secret or certificate for either.
4. **Role assignments.**
   - `pipeline-deploy`: Contributor on the workload resource group; Storage Blob Data Contributor on the state storage account.
   - `pipeline-plan`: Reader on the workload resource group; Storage Blob Data Reader on the state container.
5. **Federated credentials** (issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`).
   - `pipeline-deploy`: environment `production`, and branch `main`.
   - `pipeline-plan`: pull request, and branch `main`.
6. **Repository secrets:** `AZURE_CLIENT_ID` (deploy), `AZURE_PLAN_CLIENT_ID` (read-only), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `PLAN_PASSPHRASE`.
7. **GitHub settings.** Default workflow permissions: read-only. Environment `production` with a required reviewer, restricted to `main`. Ruleset on `main` as described under [Security model](#security-model).
8. Push a branch and open a pull request.

Local runs need `terraform init`, with your own account holding the Storage Blob Data Contributor role on the state container. Plans are saved with `-out=tfplan`; `tfplan` and `*.tfvars` are git-ignored.

## Teardown

1. Run the **Destroy** workflow, type `destroy`, and approve the deployment. This removes everything Terraform manages.
2. Delete the workload and state resource groups.
3. Delete both app registrations (this removes their federated credentials).
4. Confirm no role assignments remain and that nothing is left running.

## Limitations

- **Self-approval is allowed.** "Prevent self-review" is off because there is a single maintainer. On a team, turn it on so a second person approves each deployment.
- **Actions are pinned to version tags, not commit SHAs**, and Checkov is installed unpinned. Pinning to SHAs and adding Dependabot would tighten the supply chain.
- **Shared key access on the state storage account is still enabled.** Terraform and the pipelines use Entra authentication, but disabling shared keys would remove the option entirely.
- **Scope is small.** One virtual network and one resource group. The pattern scales to more resources, but a larger estate would also need per-environment state, modules and a policy layer.
# platform-workflows

Shared GitHub Actions workflows for my Terraform projects.

| Workflow | Trigger | What it does |
|---|---|---|
| **Terraform Plan** (`.github/workflows/terraform-plan.yml`) | Manual | Plans one project against one or more of `workloads-dev`, `workloads-stage`, `workloads-prod`, `security`. **Plan-only:** nothing is applied, no plan file is written, and no artifact is uploaded. The plan is shown in the run's job summary. |
| **Security Review** (`.github/workflows/security-review.yml`) | Every PR push | Claude security review. Fails on findings, and also fails if the scan doesn't finish. Meant to be a required check. Rules are in `.github/claude-security/`. |
| **Claude Code Review** (`.github/workflows/claude-code-review.yml`) | PR opened or marked ready | General Claude review (Sonnet 5.6) posted as inline comments. Advisory, doesn't block. Re-run the job to review again. |
| **Lint** (`.github/workflows/lint.yml`) | Every PR, and pushes to `main` | actionlint (with shellcheck), zizmor (Actions security), `terraform fmt`/`validate` and TFLint on `bootstrap/`, and a JSON syntax check. Required check. |

## How Terraform Plan works

```
Run workflow (project, ref, ☑ workloads-dev ☐ workloads-stage ☐ workloads-prod ☐ security)
  └─ setup: env list from the checkboxes, read projects/<project>/project.json
      └─ plan (matrix, one job per env, GitHub Environment = env)
           ├─ GitHub App token (Contents: read, this project repo only) → checkout project
           ├─ OIDC → assume gha-terraform-plan-<project>-<env> (read-only)
           ├─ terraform fmt -check · init (S3 backend <env>.tfbackend) · validate
           └─ terraform plan -var-file=<env>.tfvars -detailed-exitcode   (no -out)
```

Design choices:
- **No stored AWS keys.** Each job gets short-lived credentials through GitHub OIDC. The role's trust
  policy pins `sub` to `repo:musafajones/platform-workflows:environment:<env>`, so a workloads-dev job
  can't assume the workloads-prod role.
- **Read-only roles.** `ReadOnlyAccess`, plus read on that env's own state key and write on
  its `.tflock` file only (S3 native locking). The other envs' state keys are explicitly denied.
- **Plans leave nothing behind.** There is no `-out` and no `upload-artifact`. A saved plan can contain
  secrets in plain text and could later be applied by mistake.
- **Cross-repo checkout with a GitHub App,** not a PAT. Tokens are minted per job, limited to one repo with read-only
  Contents, and revoked when the job ends.
- **Actions pinned to commit SHAs** (with the version in a comment), so a moved tag can't change what runs.
- `fail-fast: false`, so a failing workloads-prod plan doesn't cancel the others.

## Layout

```
.github/workflows/terraform-plan.yml
projects/<project>/project.json        repo name, default ref, working dir, Terraform version, region
projects/<project>/<env>.tfbackend     S3 backend settings (bucket, key, region, use_lockfile)
projects/<project>/<env>.tfvars        non-secret per-env inputs
bootstrap/                             one-time Terraform: state bucket, OIDC provider, plan roles,
                                       Claude review API key secret + read role (claude-review.tf)
```

## One-time setup

1. **Bootstrap AWS** (admin credentials, from your laptop):
   ```sh
   terraform -chdir=bootstrap init
   terraform -chdir=bootstrap apply
   terraform -chdir=bootstrap output
   ```
   If the account already has the GitHub OIDC provider, add `-var create_oidc_provider=false`.
   Bootstrap state stays local. Keep `bootstrap/terraform.tfstate` safe (it is gitignored).
   Commit `bootstrap/.terraform.lock.hcl`.
2. **Fill in the bucket:** replace `ACCOUNT_ID` in `projects/cloud-phone/*.tfbackend` with your
   account ID (or paste the `state_bucket` output). The workflow refuses to run until you do.
3. **Create the GitHub repo** `musafajones/platform-workflows` and push.
   Environments in a *private* repo need GitHub Pro/Team/Enterprise. On the Free plan, make this
   repo public. It holds no secrets (role ARNs and an app client ID are not secret).
4. **Create the GitHub App** (Settings → Developer settings → GitHub Apps → New):
   no webhook, Repository permissions → **Contents: Read-only**, "Only on this account".
   Generate a private key, then install the app on **Cloud-Phone** only. In this repo, add:
   - Variable `PLAN_APP_CLIENT_ID` = the app's Client ID
   - Secret `PLAN_APP_PRIVATE_KEY` = the `.pem` contents
5. **Create Environments** `workloads-dev`, `workloads-stage`, `workloads-prod`, `security` (Settings → Environments). Each gets the variable
   `AWS_PLAN_ROLE_ARN` = the matching `plan_role_arns` output. Optional: limit `workloads-prod` and `security` to the `main` branch.
6. **Project repo:** Cloud-Phone's `infra/` must have `backend "s3" {}` on the ref you plan.

## Claude PR reviews: API key

Security Review and Claude Code Review in each repo read the Anthropic API key at run time from
AWS Secrets Manager (`ci/anthropic-api-key`). No repo stores it as a GitHub secret.

```
PR push → job (id-token: write) → OIDC → gha-claude-review (sub = repo:<owner>/<repo>:pull_request)
        → secretsmanager:GetSecretValue on that one secret → masked env var → AWS creds cleared → Claude
```

Design choices:
- **One copy of the key.** Rotating it is one `put-secret-value`, and every repo picks it up on its next run.
- **Terraform never sees the value.** It creates the empty secret only. A value set in Terraform would sit in
  plain text in the state file.
- **The role can read that one secret and nothing else.** It trusts only `pull_request` runs in the repos
  listed in `claude_review_repositories`. Fork PRs get no OIDC token, and the workflows refuse them anyway.
- **Credentials are cleared right after the fetch,** so Claude, which reads PR content, never holds AWS credentials.

Setup (after the bootstrap apply):
```sh
# 1. Put the key in. Read it from a prompt so it stays out of shell history.
read -rs KEY && aws secretsmanager put-secret-value \
  --secret-id ci/anthropic-api-key --secret-string "$KEY" && unset KEY

# 2. In each repo, set the role ARN as an Actions *variable* (it isn't secret).
gh variable set AWS_CLAUDE_REVIEW_ROLE_ARN -R musafajones/<repo> \
  --body "$(terraform -chdir=bootstrap output -raw claude_review_role_arn)"
```

**Adding a repo:** add it to `claude_review_repositories` in `bootstrap/variables.tf`, apply, copy the two
workflows and `.github/claude-security/`, and set the variable. **Rotating:** create a new key in the
Claude Console, run step 1 again, then delete the old key.

## Running it

Actions → **Terraform Plan** → Run workflow → pick the project, optionally a branch/tag/SHA, tick the
environments. Each env shows up as its own job. Open the run summary to see the plan.

Result per env: ✅ no changes · 📝 changes (still a green job) · ❌ failed.

## Adding a project

1. Add `projects/<name>/project.json`, plus `<env>.tfbackend` and `<env>.tfvars` for each env.
2. Add `<name>` to the `project` input's `options` in the workflow.
3. Bootstrap the project in its own workspace, so the existing project's resources stay put:
   `terraform -chdir=bootstrap workspace new <name>`, then
   `apply -var project=<name> -var create_oidc_provider=false -var 'claude_review_repositories=[]'`
   (the Claude review secret and role are account-wide and already exist).
   Note that each GitHub Environment holds one `AWS_PLAN_ROLE_ARN`. For a second project, either name the
   variable per project (for example `AWS_PLAN_ROLE_ARN_<NAME>`, and read it in the workflow with
   `vars[format(...)]`) or share one role per env across projects.
4. Install the GitHub App on the new repo.

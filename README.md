# items-api: multi-environment CI/CD with GitHub Actions, Docker Hub and EC2

A small REST API with a production-style pipeline across three branches:

| Branch | Environment | Deploys to | Runner label | Approval |
| --- | --- | --- | --- | --- |
| `dev` | dev | DEV EC2 | `dev` | none |
| `qa` | qa | QA EC2 | `qa` | none (optional) |
| `main` | production | PROD EC2 | `production` | required reviewer |

## How the pipeline flows

```
push to dev / qa / main
        │
        ▼
┌──────────────── GitHub-hosted runner (ubuntu-latest) ────────────────┐
│ test:  npm ci → npm test → npm audit                                 │
│ build: docker build → Trivy scan → push to Docker Hub                │
│        tags: <user>/items-api:sha-<7 chars>   (immutable, deployed)  │
│              <user>/items-api:dev | qa | latest (moving pointer)     │
└──────────────────────────────────────────────────────────────────────┘
        │ outputs: environment + image tag
        ▼
┌──────────── Self-hosted runner on the matching EC2 ──────────────────┐
│ deploy: (production waits for approval)                              │
│         docker pull → stop old container → run new → /health check   │
│         health check fails → automatic rollback to previous image    │
└──────────────────────────────────────────────────────────────────────┘
```

Pull requests into `dev`, `qa` or `main` run only the **test** job, so broken code is caught before merge.

Typical promotion: feature branch → PR to `dev` → PR `dev` → `qa` → PR `qa` → `main`.

## Project layout

```
.github/workflows/ci-cd.yml   the pipeline
scripts/deploy.sh             runs on each EC2: pull, run, health check, rollback
src/app.js, src/server.js     Express REST API (/health, /api/items)
test/app.test.js              tests using Node's built-in test runner
Dockerfile                    multi-stage, non-root, with HEALTHCHECK
```

## One-time setup

### 1. Docker Hub

1. Create a repository `items-api` (private or public).
2. Create an access token: Account settings → Personal access tokens (Read & Write).

### 2. Three EC2 instances (dev, qa, production)

On each instance (Ubuntu 22.04/24.04 shown):

```bash
sudo apt-get update && sudo apt-get install -y docker.io curl
sudo systemctl enable --now docker
sudo usermod -aG docker ubuntu   # let the runner user use Docker; log out and in again
```

Security group: allow the app port (e.g. 80) from your ALB or IP. Outbound HTTPS (443) must be open, because the runner connects **out** to GitHub; no inbound port is needed for the runner.

### 3. Install a self-hosted runner on each EC2

GitHub repo → Settings → Actions → Runners → **New self-hosted runner** → Linux. Run the commands it shows, and at the `config.sh` step add the label for that machine:

```bash
./config.sh --url https://github.com/<you>/<repo> --token <TOKEN> \
  --name prod-ec2 --labels production --unattended
sudo ./svc.sh install && sudo ./svc.sh start   # run as a service so it survives reboots
```

Use `--labels dev` on the DEV box, `--labels qa` on QA, `--labels production` on PROD. The `deploy` job picks the machine with `runs-on: [self-hosted, linux, <environment>]`.

### 4. GitHub Environments

Settings → Environments → create `dev`, `qa`, `production`.

- **production** → add *Required reviewers* (you or your lead) and restrict *Deployment branches* to `main`.
- Restrict `qa` to branch `qa` and `dev` to branch `dev`.

### 5. Secrets and variables

| Name | Type | Where | Example |
| --- | --- | --- | --- |
| `DOCKERHUB_USERNAME` | Variable | Repository | `nilesh` |
| `DOCKERHUB_TOKEN` | Secret | Repository | Docker Hub access token |
| `APP_PORT` | Variable | Each environment | `80` (defaults to 80) |
| `APP_URL` | Variable | Each environment | `http://qa.example.com` |
| `APP_ENV_FILE` | Secret | Each environment | multi-line `KEY=value` app config (DB URL etc.) |

### 6. Create the branches

```bash
git checkout -b dev && git push -u origin dev
git checkout -b qa  && git push -u origin qa
```

Protect `main` and `qa` (Settings → Branches): require a pull request and the **Lint & test** check to pass.

## Run locally

```bash
npm ci
npm test
docker build -t items-api .
docker run -p 3000:3000 items-api
curl localhost:3000/health
curl -X POST localhost:3000/api/items -H 'Content-Type: application/json' -d '{"name":"demo"}'
```

## Why it's built this way (interview talking points)

- **Immutable tags:** each deploy uses `sha-<commit>`, so you always know exactly what is running, and rollback means running the previous tag. `latest` alone can't tell you that.
- **CI and CD on different machines:** building on GitHub-hosted runners keeps the EC2s free of build tools and source code; the EC2 only pulls and runs images.
- **Outbound-only runners:** self-hosted runners poll GitHub over HTTPS, so no SSH port needs to be open to the internet and no SSH keys are stored in GitHub.
- **Approval gate:** the `production` environment needs a reviewer before the deploy job starts.
- **Health check + auto rollback:** `deploy.sh` waits for `/health`; if it fails, it restarts the previous image.
- **Security:** Trivy blocks images with fixable HIGH/CRITICAL CVEs, `npm audit` checks dependencies, the container runs as non-root, secrets come from GitHub Environments and the env file is deleted after deploy.
- **Concurrency:** one run per branch at a time; deploys are never cancelled half-way.

## Next improvements

- Build once and **promote the same image** (retag `sha-xxx` from qa to production) instead of rebuilding on `main`.
- Put an ALB in front of 2+ production instances and deploy them one at a time (rolling) for zero downtime.
- Use AWS SSM Parameter Store or Secrets Manager for app config instead of `APP_ENV_FILE`.
- Add Slack notifications on deploy success or failure.

# DevOps Task Manager

[![CI](https://github.com/dualangalakshan002/devops-task-manager/actions/workflows/ci.yml/badge.svg)](https://github.com/dualangalakshan002/devops-task-manager/actions/workflows/ci.yml)

A small full-stack task manager that I built to practise a complete DevOps workflow, from a local `docker compose up` to an HTTPS deployment on AWS with monitoring and one-click rollback.

The app itself is simple on purpose. The interesting part is everything around it: three API replicas behind an Nginx load balancer, a CI pipeline that scans and smoke-tests every image, infrastructure as code, and a deployment that uses no SSH keys and no AWS access keys.

## What it does

- React frontend to add, complete and delete tasks
- Node.js REST API, three replicas, load balanced with Nginx (round-robin with failover)
- PostgreSQL for storage
- Every API response carries an `X-Served-By` header, and the UI shows which replica answered, so you can watch the load balancing work

## Architecture

```mermaid
flowchart LR
    user([Browser]) -->|HTTPS 443| nginx

    subgraph ec2[EC2 instance, Docker Compose]
        nginx[Nginx<br/>TLS, static files,<br/>load balancer]
        nginx --> api1[api-1]
        nginx --> api2[api-2]
        nginx --> api3[api-3]
        api1 --> db[(PostgreSQL)]
        api2 --> db
        api3 --> db

        prom[Prometheus] -.scrape.-> nodeexp[node-exporter]
        prom -.scrape.-> nginxexp[nginx-exporter]
        nginxexp -.-> nginx
        grafana[Grafana] --> prom
    end

    admin([Me]) -.SSM port forward.-> grafana
```

Only ports 80 and 443 are open. The API replicas, the database, Prometheus and Grafana are not reachable from the internet.

## Pipeline

```mermaid
flowchart LR
    pr[Pull request] --> ci

    subgraph ci[CI]
        direction LR
        lint[Lint and test<br/>backend, frontend] --> build[Build images]
        build --> scan[Trivy scan]
        scan --> smoke[Smoke test<br/>full stack]
    end

    ci -->|merge to main| push[Push to GHCR]
    push --> approve{Manual<br/>approval}
    approve --> oidc[AWS login<br/>with OIDC]
    oidc --> ssm[Deploy through SSM]
    ssm --> check[HTTPS health check]
```

1. **Pull request.** `main` is protected by a ruleset. Nothing gets in without a pull request and three passing checks.
2. **CI.** Backend and frontend are linted and tested in parallel (the backend has an 80% coverage gate). Then the images are built, the Nginx and Prometheus configs are validated, both images are scanned with Trivy, and the whole stack is started with Compose for a smoke test that checks that requests reach all three replicas.
3. **Push.** Only from `main`, and only the exact images that passed the scan and the smoke test. Tags look like `42-a1b2c3d` (run number and short commit SHA).
4. **Deploy.** A separate workflow waits for approval in the `production` environment, gets short-lived AWS credentials through OIDC, and runs the deployment on the server with AWS Systems Manager.
5. **Rollback.** A manual workflow takes an older image tag, validates it, checks that the images exist, and redeploys it through the same path.

## Tech stack

| Area | Tools |
|---|---|
| Frontend | React 19, Vite |
| Backend | Node.js 22, Express 5, `pg` |
| Database | PostgreSQL |
| Tests and lint | Jest, supertest, ESLint, oxlint |
| Containers | Docker (multi-stage builds), Docker Compose |
| Load balancer | Nginx |
| CI/CD | GitHub Actions, GitHub Container Registry |
| Image scanning | Trivy |
| Infrastructure | Terraform (remote state in S3), AWS EC2 |
| Server setup | Ansible (`ansible-pull`) |
| Access | GitHub OIDC, AWS Systems Manager (no SSH) |
| HTTPS | Let's Encrypt (certbot), DuckDNS |
| Monitoring | Prometheus, Grafana, node-exporter, nginx-prometheus-exporter |

## Run it locally

You need Docker with the Compose plugin.

```bash
git clone https://github.com/dualangalakshan002/devops-task-manager.git
cd devops-task-manager
cp .env.example .env        # then change the password in .env
docker compose up -d --build --wait
```

Open http://localhost:8080.

To see the load balancing:

```bash
for i in 1 2 3 4 5 6; do curl -s -D - -o /dev/null http://localhost:8080/api/health | grep -i x-served-by; done
```

To see the failover, stop one replica and run the loop again. Every request still succeeds.

```bash
docker compose stop api-2
```

Stop everything:

```bash
docker compose down        # add -v to also delete the database volume
```

### Tests

```bash
cd backend
npm ci
npm test         # Jest with coverage
npm run lint
```

## API

| Method | Path | Description | Success |
|---|---|---|---|
| GET | `/api/health` | Health check, also checks the database | 200 (503 if the database is down) |
| GET | `/api/tasks` | List tasks | 200 |
| POST | `/api/tasks` | Create a task: `{"title": "..."}` | 201 |
| PUT | `/api/tasks/:id` | Update `title` and/or `completed` | 200 |
| DELETE | `/api/tasks/:id` | Delete a task | 204 |

Invalid input returns 400 and an unknown task returns 404.

## Project structure

```text
.
├── .github/workflows/    ci.yml, deploy.yml, rollback.yml
├── backend/              Express API, tests, Dockerfile
├── frontend/             React app, Nginx config, Dockerfile
├── db/                   init.sql
├── infra/
│   ├── terraform/
│   │   ├── bootstrap/    S3 bucket for the Terraform state
│   │   └── main/         EC2, security group, IAM, GitHub OIDC
│   └── ansible/          server.yml (swap, Docker, files, secrets, cron)
├── monitoring/           Prometheus config, Grafana datasource and dashboard
├── scripts/              deploy.sh, renew-cert.sh, ssm-deploy.sh
├── docker-compose.yml        local and CI
└── docker-compose.prod.yml   production (images from GHCR, HTTPS, monitoring)
```

## Deploy it to your own AWS account

This is an outline, not a copy-paste script. You need an AWS account, Terraform 1.11 or newer, the AWS CLI, a fork of this repository, and a free DuckDNS subdomain.

1. **Point the code at your fork.** Change the repository and owner names in the Dockerfile labels, `docker-compose.prod.yml`, `scripts/ssm-deploy.sh` and the Terraform variables (`github_repo`, `state_bucket_name`).
2. **Create the state bucket.** Run `terraform init` and `terraform apply` in `infra/terraform/bootstrap`. This is done once.
3. **Create the infrastructure.** Run `terraform init` and `terraform apply` in `infra/terraform/main`. This creates the server, the security group, the instance role, the GitHub OIDC provider and the deploy role.
4. **Configure GitHub.** Create an environment called `production` with a required reviewer and restrict it to `main`. Add the secrets `AWS_DEPLOY_ROLE_ARN` and `DUCKDNS_TOKEN` and the variable `DOMAIN` to that environment.
5. **Deploy.** Merge a pull request into `main`, wait for CI, and approve the deployment. The first deploy installs Docker with Ansible, starts the stack and requests the certificate.

**Cost.** A `t3.small` instance is not in the free tier. Stop the instance when you are not using it and run `terraform destroy` when you are finished. Let's Encrypt limits how many certificates one domain can get per week, so stopping and starting the server is safer than destroying and recreating it every day.

## Security

- No SSH: port 22 is closed and the server has no key pair. Access goes through AWS Systems Manager.
- No AWS access keys: GitHub Actions uses OIDC. The role's trust policy only accepts jobs from this repository's `production` environment, and the role can only send commands to this one instance.
- Containers run as non-root users, built with multi-stage builds and patched at build time.
- Images are scanned with Trivy. High and critical findings with a fix available fail the build.
- The database and Grafana passwords are generated on the server and never leave it.
- Prometheus and Grafana are bound to `127.0.0.1` and reached with SSM port forwarding.
- HTTPS with Let's Encrypt, HTTP redirects to HTTPS, TLS 1.2 and 1.3 only.
- Terraform state is in a private, encrypted, versioned S3 bucket with native lock files.
- IMDSv2 is required and the root volume is encrypted.

## Monitoring

Prometheus scrapes the host (node-exporter) and Nginx (nginx-prometheus-exporter) every 15 seconds. Grafana loads its datasource and dashboard from files in this repository, so the dashboard is version controlled. It shows Nginx status, requests per second, active connections, CPU, memory and swap, and disk usage.

## Known limitations

I kept the scope small, and these are the things I would add next.

- **Single server.** Three replicas on one machine show load balancing and failover between containers, but the instance itself is a single point of failure.
- **No authentication.** Anyone who can reach the site can read and change the tasks.
- **No rate limiting or security headers** in Nginx yet.
- **No database backups.**
- **No alerting, and no application metrics.** The dashboard covers traffic and saturation, not error rate or latency.
- **Rollback only swaps the images.** It does not handle database schema changes.
- **Build attestations are turned off**, because the registry rejected the default attestation manifest during the push step.
- **Actions are pinned to version tags**, not to commit SHAs.

## What I learned

- A "permission denied" error is not always about permissions. When my registry push was denied after every layer had uploaded, the token was fine and the real cause was the attestation manifest.
- Tools change under you. My OIDC login failed because GitHub had changed the subject claim format for new repositories. Reading the real claim in CloudTrail solved it in minutes, after guessing had not.
- A fix has to land in the right image stage. My first `apk upgrade` was in the build stage and changed nothing in the final image.
- `localhost` inside a container can resolve to IPv6. My health checks only passed after I switched to `127.0.0.1`.
- A reload is not instant. My deploy check ran before Nginx had picked up the new certificate, and it only caught that because it verified the certificate properly.


# river-levels-infra

Terraform for hosting the [river levels API](https://github.com/shane28r/river-levels-api) on AWS.

So far it creates:

- The ECR repositories that hold the Docker images: `river-levels/api`, `river-levels/client` and `river-levels/ingestor`. Each one keeps its 30 newest tagged images, and never deletes the one tagged `stable`. Only the `latest` and `stable` tags can move from one image to another.
- A role that lets GitHub Actions push images to them, without an AWS key stored in GitHub.
- A small server that runs PostgreSQL and the ingestor, with the database on its own disk.

## Layout

| Path | Purpose |
| --- | --- |
| `terraform/versions.tf` | Terraform and provider versions |
| `terraform/providers.tf` | AWS provider and default tags |
| `terraform/backend.tf` | Remote state in S3 |
| `terraform/ecr.tf` | Docker image repositories and their clean-up rules |
| `terraform/github.tf` | The GitHub login, and the role that pushes images |
| `terraform/server.tf` | The server, its data disk, and what it's allowed to do |
| `terraform/server/` | The files put on the server: Docker Compose, scripts and the daily schedule |
| `scripts/create-passwords.sh` | Creates the database passwords, once |
| `terraform/variables.tf` | Input variables |
| `terraform/outputs.tf` | Values other tools need, such as image repository URLs |
| `.github/workflows/ci.yml` | Runs `make check` on every push and pull request |

## Setup

Install Terraform 1.17 or a later 1.x release:

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform
```

Then run the checks, which need no AWS account or credentials:

```bash
make check
```

## Connecting to AWS

Remote state needs an existing private S3 bucket with versioning turned on. This project doesn't create that bucket.

1. Copy `terraform/backend.hcl.example` to `terraform/backend.hcl` and fill in the bucket name.
2. Choose your AWS credentials, for example with `export AWS_PROFILE=<profile>`.
3. Copy `terraform/terraform.tfvars.example` to `terraform/terraform.tfvars` and fill in the name of the bucket that holds the daily readings.
4. Run `make init`, then `make plan` to see what would change.

## How GitHub pushes images

When a workflow runs, GitHub can give it a signed token saying which repository and branch it is running from. AWS checks that token and hands back a temporary login for the `river-levels-github-images` role. This is called OIDC. The role can push and read images in the three repositories above, and nothing else.

Only the `main` branches of `river-levels-api` and `river-levels-client` can use the role. To let another repository in, add a line to `github_image_publishers` in `terraform/github.tf`.

Each of those repositories needs the AWS account ID to find the role. After applying this project:

1. Run `terraform -chdir=terraform output github_images_role_arn`. The account ID is the 12-digit number in the result.
2. In each repository on GitHub, open **Settings → Secrets and variables → Actions** and choose **New repository secret**.
3. Name it `AWS_ACCOUNT_ID`, and paste in the 12 digits.

## The server

One small ARM server in London runs Docker Compose with two things: PostgreSQL, which is always on, and the Java ingestor, which runs when asked or once a day and then stops. Nothing can connect to it from the internet. You log in with your AWS login, through a service called Session Manager.

It costs about $26 a month before VAT: $13.72 for the server, $8.35 for its disks and $3.65 for its internet address. A long load can add a little, at $0.04 for each hour of processor time above the server's normal allowance.

### Setting it up

Do these once, in this order, with `export AWS_PROFILE=<profile>` set.

1. **Install the Session Manager plugin**, which lets your Mac connect to the server: `brew install --cask session-manager-plugin`
2. **Publish the ingestor**, from the `river-levels-combined` repository: `./push-ingestor.sh --stable`. The server only runs the image tagged `stable`. It has to be a version that can use the server's own AWS permissions, because the server has no AWS key.
3. **Create the database passwords:** `./scripts/create-passwords.sh`. They go straight into AWS Parameter Store, encrypted. They are never shown, and Terraform never sees them.
4. **Check the plan:** `make plan`. It should only add things, and say `0 to destroy`.
5. **Create the server:** `terraform -chdir=terraform apply`, from the `main` branch. Give it about 5 minutes to set itself up.
6. **Connect and start the first load:** `make connect`, then `ingest --start-date=2024-01-01`. It loads one day at a time and takes several hours. You can close your Mac.
7. **When it has finished, turn on the daily run:** `ingest schedule on`. Leave this until last: with an empty database, a daily run would start from January 2025.

### Running the ingestor

After `make connect`:

| Command | What it does |
| --- | --- |
| `ingest` | Loads the days since the newest one loaded |
| `ingest --start-date=2024-01-01` | Loads every day from this date up to today |
| `ingest --date=2024-09-15` | Loads one day |
| `ingest log` | Shows progress. Ctrl+C stops watching, not the load |
| `ingest status` | Shows what is running and the newest days loaded |
| `ingest missing` | Lists days that are in the archive but haven't been loaded |
| `ingest stop` | Stops the current load |
| `ingest schedule on` / `off` | Turns the daily run, at 12:00 UTC, on or off |

**To add older years,** work backwards one year at a time. For 2023, run `ingest --start-date=2023-01-01`. It loads 2023, then downloads and skips the later days it already has. It doesn't know when to stop, so either leave it to finish or run `ingest stop` once `ingest log` shows it has reached 2024. A daily run that falls due meanwhile is skipped, and the next one catches up.

**There is no alert if data stops arriving.** The ingestor can report success when files are missing, so run `ingest status` now and then. The newest day is normally two days ago.

**To release a new version,** run `./push-ingestor.sh --stable`. The next run uses it.

### Looking at the database

Run `make database` and leave it open. The database is then at `localhost:5433`, called `river_levels`, with the user `postgres`. This prints the password:

```bash
aws ssm get-parameter --region eu-west-2 --name /river-levels/db/admin-password --with-decryption --query Parameter.Value --output text
```

### Changing it

- **Editing a file in `terraform/server/` replaces the server.** The plan says `aws_instance.server must be replaced`. The data disk moves to the new server, so nothing loaded is lost, but don't apply while a load is running.
- **A bigger server:** change `server_type`. The server restarts.
- **A bigger disk:** raise `data_disk_gb`, apply, then run `sudo reboot` on the server. A disk can't be made smaller.
- **Turning it off:** stop the server in the AWS console, under EC2. The disks still cost about $8 a month.
- **Deleting it for good:** Terraform refuses to delete the data disk until you remove `prevent_destroy` in `terraform/server.tf`. There are no backups, so the readings would have to be loaded again from the archive.

If the server doesn't seem to work, connect to it and look at `sudo cat /var/log/cloud-init-output.log` for the setup, or `sudo journalctl -u river-levels` for the database.

## What stays out of Git

State, saved plans, `*.tfvars`, `backend.hcl` and keys are all ignored. `.terraform.lock.hcl` is committed so that every machine uses the same provider builds.

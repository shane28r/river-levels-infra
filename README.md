# river-levels-infra

Terraform for hosting the [river levels website](https://github.com/shane28r/river-levels-client) and its [API](https://github.com/shane28r/river-levels-api) on AWS.

It creates:

- The ECR repositories that hold the Docker images: `river-levels/api`, `river-levels/client` and `river-levels/ingestor`. Each one keeps its 30 newest tagged images, and never deletes the one tagged `stable`. Only the `latest` and `stable` tags can move from one image to another.
- A role that lets GitHub Actions push images to them, without an AWS key stored in GitHub.
- A small server that runs the website, the API, PostgreSQL and the ingestor, with the database on its own disk.
- A public HTTPS address for the website, through Amazon CloudFront.

## Layout

| Path | Purpose |
| --- | --- |
| `terraform/versions.tf` | Terraform and provider versions |
| `terraform/providers.tf` | AWS provider and default tags |
| `terraform/backend.tf` | Remote state in S3 |
| `terraform/ecr.tf` | Docker image repositories and their clean-up rules |
| `terraform/github.tf` | The GitHub login, and the role that pushes images |
| `terraform/server.tf` | The server, its data disk, and what it's allowed to do |
| `terraform/website.tf` | CloudFront, and the server's fixed address |
| `terraform/server/` | The files put on the server: Docker Compose, scripts and the daily schedule |
| `scripts/create-passwords.sh` | Creates any database passwords that don't exist yet |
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

One small ARM server in London runs Docker Compose with four parts:

| Part | What it does | When it runs |
| --- | --- | --- |
| `client` | nginx, which serves the website and passes `/api/` on to the API | Always |
| `api` | Reads the database, with a login that can't change anything | Always |
| `db` | PostgreSQL | Always |
| `ingestor` | Loads the daily readings, then updates the daily graphs | When asked, or once a day |

Visitors reach the website through CloudFront, which gives it an HTTPS address ending in `cloudfront.net`. The server only accepts connections from CloudFront, and only to the website. The database, the API's own pages and SSH aren't open to the internet. You log in with your AWS login, through a service called Session Manager.

### What it costs

About $26 a month before VAT: $13.72 for the server, $8.35 for its disks and $3.65 for its internet address. A long load can add a little, at $0.04 for each hour of processor time above the server's normal allowance.

CloudFront is free for the first 1 TB and 10 million requests each month, far more than a personal project should need. Above that AWS charges for what is used, and **nothing cuts it off automatically**. To be warned early, set up a budget alert in the AWS console, under Billing and Cost Management.

### Setting it up

Do these once, in this order, with `export AWS_PROFILE=<profile>` set.

1. **Install the Session Manager plugin**, which lets your Mac connect to the server: `brew install --cask session-manager-plugin`
2. **Publish the ingestor**, from the `river-levels-combined` repository: `./push-ingestor.sh --stable`. The server only runs the image tagged `stable`. It has to be a version that can use the server's own AWS permissions, because the server has no AWS key.
3. **Publish the API and client.** Merging to `main` in each repository builds an image. Then run **Promote** in each one, on GitHub under Actions, to tag the image `stable`.
4. **Create the database passwords:** `./scripts/create-passwords.sh`. They go straight into AWS Parameter Store, encrypted. They are never shown, and Terraform never sees them.
5. **Check the plan:** `make plan`. It should only add things, and say `0 to destroy`.
6. **Create the server:** `terraform -chdir=terraform apply`, from the `main` branch. Give it about 5 minutes to set itself up.
7. **Connect and start the first load:** `make connect`, then `ingest --start-date=2024-01-01`. It loads one day at a time and takes several hours. You can close your Mac.
8. **When it has finished, turn on the daily run:** `ingest schedule on`. Leave this until last: with an empty database, a daily run would start from January 2025.

The website's address is printed by `terraform -chdir=terraform output site_url`. If the API and client weren't promoted before step 6, promote them and run `site release` on the server.

**If the server was set up before the API and client were added,** run steps 3 and 4 before applying. Step 4 leaves the existing passwords alone and adds the API's. The plan then replaces the server and keeps the data disk.

### Releasing the API and client

Nothing changes on the server until you say so:

1. Run **Promote** in the API's or client's repository on GitHub, for the version you want.
2. Run `make connect`, then `site release`.

| Command | What it does |
| --- | --- |
| `site release` | Fetches both `stable` images, starts them, waits until they are healthy and shows their versions |
| `site status` | Shows what is running, its version and its memory use |
| `site log api` / `client` / `db` | Follows one part's log. Ctrl+C stops watching, nothing else |

The site is unavailable for a few seconds while a part is swapped. The database and any load carry on. If either image can't be fetched, nothing changes.

**To go back to an older version,** Promote that version, then run `site release` again.

**One exception:** a replaced server has no images, so it starts with whatever is `stable` at that moment, released or not.

### Running the ingestor

After `make connect`:

| Command | What it does |
| --- | --- |
| `ingest` | Loads the days since the newest one loaded |
| `ingest --start-date=2024-01-01` | Loads every day from this date up to today |
| `ingest --date=2024-09-15` | Loads one day |
| `ingest refresh` | Updates the daily graphs without loading anything |
| `ingest log` | Shows progress. Ctrl+C stops watching, nothing else |
| `ingest status` | Shows what is running, how the last run ended and the newest days loaded |
| `ingest missing` | Lists days that are in the archive but haven't been loaded |
| `ingest stop` | Stops the current load, then updates the daily graphs for the days it finished. Also stops a refresh |
| `ingest schedule on` / `off` | Turns the daily run, at 12:00 UTC, on or off |

**To add older years,** work backwards one year at a time. For 2023, run `ingest --start-date=2023-01-01`. It loads 2023, then downloads and skips the later days it already has. It doesn't know when to stop, so either leave it to finish or run `ingest stop` once `ingest log` shows it has reached 2024. A daily run that falls due meanwhile is skipped, and the next one catches up.

**There is no alert if data stops arriving.** The ingestor can report success when files are missing, so run `ingest status` now and then. The newest day is normally two days ago.

**To release a new version,** run `./push-ingestor.sh --stable`. The next run uses it.

### The daily graphs

The website's daily graphs read a small table, `daily_maximum`, with the highest reading of each measure on each day. Working that out from every reading each time would be too slow. Every load ends by updating the table from the readings it added, so normally there is nothing to do.

**Fill the table once** if the readings were loaded before the table existed:

1. Run `make connect`, then `ingest refresh`. It reads every reading there is, so allow an hour or more. You can close your Mac.
2. Watch it with `ingest log`, or check it with `ingest status`, which says `Daily graphs: up to date` at the end.

It can't run at the same time as a load, and if it is stopped, `ingest refresh` carries on where it got to. Until it has finished, graphs have gaps or show an error. The rest of the website isn't affected.

**If readings are ever changed or deleted,** rebuild the table. Graphs have gaps until it finishes. On the server, run this, then `ingest refresh`:

```bash
sudo docker exec river-levels-db-1 psql -U postgres -d river_levels -c "TRUNCATE daily_maximum" -c "UPDATE daily_maximum_progress SET last_reading_id = 0"
```

`terraform/server/daily-maximums.sql` creates the table. It is a copy of `db/daily_maximums.sql` in `river-levels-api`, where it is tested, so change both together.

### Looking at the database

Run `make database` and leave it open. The database is then at `localhost:5433`, called `river_levels`, with the user `postgres`. This prints the password:

```bash
aws ssm get-parameter --region eu-west-2 --name /river-levels/db/admin-password --with-decryption --query Parameter.Value --output text
```

### Changing it

- **Editing a file in `terraform/server/` replaces the server.** The plan says `aws_instance.server must be replaced`. The data disk and the website's address move to the new server, so nothing loaded is lost. The website and database are off for about 5 minutes. Don't apply while a load is running.
- **A bigger server:** change `server_type`. The server restarts.
- **A bigger disk:** raise `data_disk_gb`, apply, then run `sudo reboot` on the server. A disk can't be made smaller.
- **Turning it off:** stop the server in the AWS console, under EC2. The disks still cost about $8 a month.
- **Deleting it for good:** Terraform refuses to delete the data disk until you remove `prevent_destroy` in `terraform/server.tf`. There are no backups, so the readings would have to be loaded again from the archive.

If the server doesn't seem to work, connect to it and look at `sudo cat /var/log/cloud-init-output.log` for the setup, or `sudo journalctl -u river-levels` for the database, API and website. If only the website is missing, try `site status` and `site log api`.

## What stays out of Git

State, saved plans, `*.tfvars`, `backend.hcl` and keys are all ignored. `.terraform.lock.hcl` is committed so that every machine uses the same provider builds.

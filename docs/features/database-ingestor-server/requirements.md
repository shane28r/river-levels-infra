# Requirements: Server for the Database and Ingestor

**Feature:** `database-ingestor-server`
**Stage:** 1 of 3 (Requirements). Approved 2026-12-28. The owner chose to skip the design and task documents and go straight to building it.
**Builds on:** the ECR image repositories in `terraform/ecr.tf`, already created in AWS
**Pairs with:** `push-ingestor.sh` in `river-levels-combined`, which publishes the ingestor's image

## Introduction

One small server (an EC2 instance) in London, created by Terraform. It runs Docker Compose with two things:

1. **PostgreSQL**, always on, holding the `river_levels` database.
2. **The Java ingestor**, which starts once a day, loads any new days of readings, and stops.

The API and client join the same server later. This work leaves room for them but doesn't build them.

### In scope

- The server, its disks, its network rules and its AWS permissions
- PostgreSQL and the daily ingestor run
- Loading the first data from the archive, and running the ingestor by hand
- Passwords, and a way for the owner to log in
- README instructions for all of the above

### Out of scope

- Backups and failure alerts, for now (see the agreed decisions)
- Copying the database from the owner's Mac
- The API, the client, a domain name, HTTPS and any port open to the internet
- Changes to the archive job that fills the S3 bucket
- Building or pushing images from the server
- Running `terraform apply` from GitHub Actions
- The older, stopped server (see decision 4)

## What was found

Checked on 2026-12-28 in the code, in AWS and in the database on the owner's Mac.

| Finding | Why it matters |
| --- | --- |
| A Lambda in Ireland (`eu-west-1`) saves one file a day to the archive bucket at about 11:12 UTC. Each file is for two days earlier | The ingestor only has new work once a day, after that time |
| With no options, the ingestor carries on from the day after the last one it loaded, up to today, then exits | A daily run needs no date setting, and catches up by itself after downtime |
| When a file is missing or S3 refuses access, the ingestor logs an error, moves on and still exits as a success | Its exit code can't be trusted to say that data arrived |
| If a later day loads, it never goes back for an earlier missed day | Gaps have to be spotted and filled on purpose |
| It insists on an AWS access key and secret, and can't use a server's own AWS permissions | See decision 1 |
| The database on the Mac holds 1 January 2024 to 15 December 2026: about 256 million readings, 23 GB. It has every day that the archive has for that period; 34 days are missing from the archive itself | It shows how big a fresh load will be |
| The archive starts on 22 August 2017. Loading all of it would take roughly 56 GB, estimated from the file sizes | It fits the 80 GB disk |
| The archive has nothing from 25 October 2019 to 27 April 2021 | Those 18 months can't be backfilled from it |
| Six sample files from 2017 to 2023 have every column the ingestor needs. Between 0.7% and 1.7% of their readings are for stations no longer on the Environment Agency's list, which the ingestor skips | Older years should load, with small losses |
| The ingestor has a start date but no end date: `--start-date` always runs up to today | Backfilling an older year also downloads the later files again, then skips them. It is slower but does no harm |
| On an empty database with no options, the ingestor starts from 1 January 2025 | The first load has to be told where to start, and the daily schedule must not get in first |
| Readings grow by about 85 million a year, or roughly 8 GB | Sets the disk size |
| The ingestor's image exists as `1.0.1-63` and `latest`. There is no `stable` tag yet | `stable` must be pushed before the server can use it |

**Measured on the Mac on 2026-12-28:** the ingestor loads a recent day in about 9 seconds within a limit of 800 MB of memory, once it saves readings in batches. The small server will be slower.

---

## Requirements

### Requirement 1: A server created by Terraform

**User story:** As the owner, I want the server described in code, so that I can recreate it and see every change before it happens.

**Acceptance criteria**

1. WHEN the owner runs `terraform apply` from `main` THEN Terraform SHALL create the server, its disks, its network rules and its permissions in `eu-west-2`.
2. WHEN the server starts for the first time THEN it SHALL install Docker and start PostgreSQL without anyone logging in.
3. WHEN the server restarts THEN PostgreSQL and the daily schedule SHALL come back by themselves.
4. The server SHALL use an ARM processor, to match the ingestor's image.
5. The plan SHALL NOT change or destroy the existing image repositories or the GitHub role.

### Requirement 2: A database that outlives the server

**User story:** As the owner, I want the data kept apart from the server, so that replacing the server doesn't lose it.

**Acceptance criteria**

1. The server SHALL run PostgreSQL 18, the version the current database uses.
2. The database files SHALL be on their own encrypted disk, separate from the operating system.
3. WHEN the server is replaced THEN the same data disk SHALL be attached to the new one, with its data intact.
4. IF a Terraform change would destroy the data disk THEN Terraform SHALL refuse to run it.
5. The data disk SHALL be able to grow without losing data.
6. The ingestor SHALL use its own database login, not the administrator's.

### Requirement 3: Fill the database from the archive

**User story:** As the owner, I want a fresh load from the archive, so that the server's data doesn't depend on my Mac.

**Acceptance criteria**

1. WHEN the server is first set up THEN the database SHALL be empty, and the ingestor SHALL create its own tables on its first run.
2. The owner SHALL start the first load by hand, beginning with the most recent period, so that the daily schedule can be turned on once it finishes.
3. The daily schedule SHALL stay off until the owner turns it on, so that it can't start the first load from the wrong date.
4. IF the first load is interrupted THEN the owner SHALL be able to run it again, and it SHALL carry on without loading any day twice.
5. The owner SHALL be able to backfill older periods later, working backwards, such as a year at a time.
6. WHEN a backfill is running THEN a daily run that falls due SHALL be skipped, and the next one SHALL catch up.
7. WHEN a first load or backfill finishes THEN the days loaded SHALL be compared with the archive's file list, and any that are missing SHALL be listed.

### Requirement 4: The ingestor runs every day

**User story:** As the owner, I want new readings loaded without my help, so that the data stays current.

**Acceptance criteria**

1. The ingestor SHALL run once a day at 12:00 UTC, after the archive job has finished.
2. IF the server was off at that time THEN the run SHALL start when the server is next on.
3. IF a run is still going THEN a second one SHALL NOT start.
4. The ingestor SHALL NOT be able to use so much memory that PostgreSQL is stopped.
5. WHEN a day that has already been loaded is run again THEN no readings SHALL be duplicated.
6. The owner SHALL be able to read the logs of recent runs, and old logs SHALL be removed before they fill the disk.

### Requirement 5: New ingestor versions reach the server simply

**User story:** As the owner, I want to release a new ingestor with the script I already have, so that I don't have to log in to the server.

**Acceptance criteria**

1. WHEN a daily run starts THEN the server SHALL first fetch the image tagged `stable`.
2. WHEN the owner runs `./push-ingestor.sh --stable` THEN the next run SHALL use that version.
3. IF the image can't be fetched THEN the run SHALL use the copy already on the server, and the problem SHALL be logged.
4. PostgreSQL SHALL only change version when the owner changes it in this repository.

### Requirement 6: Removed

An alert for when data stops arriving. Left out for now by the owner on 2026-12-28. The other requirements keep their numbers.

### Requirement 7: Private by default

**User story:** As the owner, I want nothing exposed to the internet, so that there is little to attack.

**Acceptance criteria**

1. The server SHALL accept no incoming connections from the internet, including SSH and PostgreSQL.
2. WHEN the owner needs a command line on the server THEN they SHALL connect through AWS Session Manager, using their AWS login.
3. WHEN the owner needs the database THEN they SHALL be able to reach it from a tool on their Mac through the same route.
4. The server SHALL only be able to fetch river levels images, read the archive bucket, read its own passwords, and use Session Manager.
5. The server SHALL NOT be able to change or delete anything in the archive bucket.

### Requirement 8: Secrets stay secret

**User story:** As the owner of a repository that may be public, I want no secrets in it, so that anyone can read it safely.

**Acceptance criteria**

1. The secrets SHALL be these two:
   - The PostgreSQL administrator's password, used to set up the database and for the owner's own access
   - The ingestor's database password
2. IF decision 1 goes the other way THEN the ingestor's S3 access key SHALL be a third secret.
3. Secrets SHALL be kept in AWS Systems Manager Parameter Store, encrypted.
4. Secrets SHALL NOT appear in Git, in Terraform's saved state, or in the server's start-up script.
5. The AWS account ID and the state bucket's name SHALL NOT appear in Git. They aren't secrets, but they are private.

The API will add a third password later, for a login that can only read.

### Requirement 9: Run things by hand

**User story:** As the owner, I want to start the ingestor myself, so that I can do the first load, fill a gap or try a new version.

**Acceptance criteria**

1. The server SHALL have one short command that runs the ingestor, with the same settings as the daily run.
2. The command SHALL accept: the ingestor's own options: `--start-date` to run from a date up to today, `--date` for one day, or nothing to carry on from the last day loaded.
3. WHEN the owner disconnects or closes their Mac THEN a run started by hand SHALL carry on.
4. The owner SHALL be able to follow a run's progress, reconnect to it later, and stop it.
5. IF any run is already going THEN a second one SHALL NOT start, and the owner SHALL be told why.
6. The owner SHALL be able to turn the daily schedule on and off.
7. The README SHALL give the exact commands, including those for the first load and for backfilling a year.

### Requirement 10: Low cost, with room to grow

**User story:** As the owner, I want to pay as little as possible, without having to start again when the API arrives.

**Acceptance criteria**

1. The running cost SHALL be about $26 a month or less, before VAT, unless the owner agrees to more.
2. The server size SHALL be a single setting, so that it can be raised later without losing data.
3. WHEN the API and client are added THEN they SHALL be able to join the same Docker Compose file and reach the database privately.

### Requirement 11: A change that is easy to check

**User story:** As someone new to Terraform, I want clear steps, so that I can apply this with confidence.

**Acceptance criteria**

1. `make check` SHALL pass, still without AWS credentials.
2. The README SHALL list, in order, what the owner does by hand, and explain each step in plain words.
3. The README SHALL explain how to turn everything off, and what would still cost money.

---

## Rough monthly cost

London prices from AWS's price list on 2026-12-28, for a server that is always on, before VAT.

| Item | Per month |
| --- | --- |
| Server: `t4g.small`, 2 GB of memory | $13.72 |
| Public internet address, which the server needs to reach AWS, S3 and the Environment Agency | $3.65 |
| Data disk, 80 GB | $7.42 |
| System disk, 10 GB | $0.93 |
| **Total** | **about $26** |

A `t4g.micro` (1 GB) would save $6.86. A `t4g.medium` (4 GB) would add $13.73. AWS advertises a free trial of the `t4g.small`, but it is due to end on 31 December 2026 and no extension was found, so it isn't counted.

---

## Decisions

### Agreed 2026-12-28

- **Starting data:** a fresh load from the archive, not a copy of the Mac's database.
- **Data disk:** 80 GB. An EBS disk can be made bigger later but not smaller.
- **Backups:** none for now. If the disk were lost, the readings could be loaded again from the archive, which would take as long as the first load.
- **Manual runs:** added as requirement 9.
- **Older data:** the owner will backfill years before 2024 by hand, probably a year at a time. The first load starts on 1 January 2024.
- **Failure alerts:** none for now. The ingestor can report success when files are missing, so the owner checks by hand that new days are arriving.
- **No end date option:** the ingestor isn't getting an `--end-date` for now.

### Also settled by the approval

1. **How the ingestor gets into S3.** *Recommended:* a small change to the Java code, so that it uses the server's own AWS permissions when no key is given. There is then no long-lived key to store or leak. The alternative needs no code change: create a read-only key and keep it in Parameter Store.
2. **Server size.** *Recommended:* `t4g.small`, which the memory test supports.
3. **Two choices suggested earlier but not yet confirmed.** *Recommended:* PostgreSQL 18, and passwords in Parameter Store.
4. **The older server.** AWS already has a stopped server called "River Levels Server", made by hand and last used in May 2025. *Recommended:* build the new one from scratch and leave the old one alone for now. Its 50 GB disk costs about $4.64 a month even while stopped, so it is worth deleting once the owner is sure nothing on it is needed. What is on it hasn't been checked.

## Needed before the server can run

- A `stable` image, made with `./push-ingestor.sh --stable`, after the code change in decision 1
- Amazon's Session Manager plugin on the owner's Mac, which isn't installed yet

## Checked against

- The ingestor, archiver and API source code, and the archive bucket's file list
- AWS's price list for `eu-west-2`
- [T4g instances and the free trial](https://aws.amazon.com/ec2/instance-types/t4/)
- [Reaching a server's ports through Session Manager](https://aws.amazon.com/blogs/aws/new-port-forwarding-using-aws-system-manager-sessions-manager)

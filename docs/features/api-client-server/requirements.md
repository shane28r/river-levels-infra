# Requirements: API and Website on the Server

**Feature:** `api-client-server`
**Stage:** 1 of 3 (Requirements). Approved 2027-01-01.
**Builds on:** `database-ingestor-server`, which is running in AWS
**Pairs with:** `docker-image-ci` in `river-levels-api` and `river-levels-client`, which build the images

## Introduction

The server already runs PostgreSQL and the ingestor. This adds two more containers to the same Docker Compose file, and a way for people to reach them:

1. **The API**, which reads the database.
2. **The client**, which is nginx serving the website and passing `/api/` on to the API.
3. **A public HTTPS address** in front of the client.

### In scope

- The API and client containers, their settings and their memory limits
- A read-only database login for the API
- A public HTTPS address, with or without our own domain name
- Releasing new API and client versions by hand
- README instructions

### Out of scope

- User accounts or a login page: the site is public and read-only
- A second server, a load balancer, or staying up while the server is replaced
- Backups, alerts and monitoring
- Running `terraform apply` from GitHub Actions
- Buying a domain name
- Making the daily readings faster, which has its own requirements in `river-levels-api`
- The server checking for new versions by itself
- Repairing the archive job (see "Found along the way")

## What was found

Checked on 2027-01-01 in the code, in AWS and on the server. Nothing was changed.

| Finding | Why it matters |
| --- | --- |
| The server is healthy. Every archive file from 28 April 2021 to 26 December 2026 is loaded: about 527 million readings, 48 GB | There is real data to show |
| The data disk has 30 GB free of 80 GB | There is room for the API and client, and for about three more years of readings |
| **One station's daily maximums for a year didn't finish in 40 seconds.** The database has no index on station and time together, so it reads the station's whole history from all over the disk | The website gives up after 10 seconds, so the daily graph on the station page will usually show an error until the speed-up is live. See requirement 5 |
| The query behind the station list takes about 30 milliseconds | The map, search and station details need no such work |
| The server has 1.8 GB of memory, with about 1.1 GB available while the ingestor is idle. A load may use up to 1 GB | It is tight while a load runs. See requirement 6 |
| The client sends `/api/` to a container called `api`, and passes on nothing else | The browser sees one address, so CORS isn't needed. The API's `/health` and `/docs` stay private |
| The browser also calls the Environment Agency, CARTO (maps) and Google Charts directly | The server doesn't carry that traffic |
| The API has images in ECR but no `stable` tag. The client has no images: its pipeline isn't merged | Both are needed first. See "Needed before this can go live" |
| The change that lets the client's pipeline push images is in `main`, but not yet in AWS | One `terraform apply` from `main` is due |
| The database login script only runs on an empty database | The API's login has to be added to the existing database another way |

---

## Requirements

### Requirement 1: The API and client run on the existing server

**User story:** As the owner, I want both on the server I already pay for, so that hosting stays cheap.

**Acceptance criteria**

1. WHEN the server starts THEN the API and client SHALL start by themselves, after the database.
2. IF the API or client stops unexpectedly THEN it SHALL be restarted.
3. IF the database is down THEN the website SHALL still load, and show its own error messages where data is missing.
4. WHEN this is applied THEN the loaded readings and the choice of daily schedule SHALL be kept, even if the server is replaced.
5. IF the API or client can't start THEN the database and ingestor SHALL carry on working.

### Requirement 2: A public website over HTTPS

**User story:** As a visitor, I want to open the site at a secure address, so that my browser trusts it.

**Acceptance criteria**

1. WHEN a visitor opens the public address THEN they SHALL get the website over HTTPS, with a certificate that renews itself.
2. WHEN a visitor uses `http://` THEN they SHALL be sent to `https://`.
3. WHEN a visitor opens or refreshes a link to a page inside the site, such as `/station?ref=...`, THEN that page SHALL load.
4. The website and API SHALL share one address.
5. The site SHALL work without our own domain name, and adding one later SHALL NOT need a rebuild of the images.

### Requirement 3: Only the website is public

**User story:** As the owner, I want as little exposed as possible, so that there is little to attack.

**Acceptance criteria**

1. Visitors SHALL only be able to reach the client. The API SHALL be reachable only through the client's `/api/`.
2. PostgreSQL, SSH, and the API's `/health` and `/docs` SHALL NOT be reachable from the internet.
3. The server SHALL accept web traffic only from the service that provides the HTTPS address, not directly from anyone.
4. Logging in SHALL still be through Session Manager only.

### Requirement 4: The API can only read

**User story:** As the owner, I want the API to have its own limited login, so that a fault in it can't damage the data.

**Acceptance criteria**

1. The API SHALL use its own database login, which can read the tables it needs and change nothing.
2. The login SHALL be added to the existing database without reloading any data.
3. IF the ingestor creates a table again THEN the API SHALL still be able to read it.
4. The password SHALL be kept in Parameter Store with the other two, and SHALL NOT appear in Git, in Terraform's state or in the server's start-up script.

### Requirement 5: Moved to the API

Making the station page's daily graph fast enough is still going ahead, as its own piece of work in the `river-levels-api` repository. The owner decided on 2027-01-01 that it doesn't need a requirement here. The other requirements keep their numbers.

### Requirement 6: Everything fits in the server's memory

**User story:** As the owner, I want one busy part not to stop the others, so that the site stays up during the daily load.

**Acceptance criteria**

1. The API and client SHALL each have a memory limit.
2. WHEN the ingestor is running THEN the website SHALL keep working, though it may be slower.
3. Memory use SHALL be measured during a load. IF 2 GB isn't enough THEN the owner SHALL be asked before the server is made bigger.

### Requirement 7: The owner releases new versions by hand

**User story:** As the owner, I want to choose when a new version goes live, with one simple command.

**Acceptance criteria**

1. The server SHALL run the images tagged `stable`.
2. WHEN the owner has run Promote in GitHub THEN nothing SHALL change on the server until they run a release command there. The exception is a replaced server, which starts with whatever is `stable` then.
3. WHEN the owner runs the release command THEN the server SHALL fetch the `stable` API and client images and start using them.
4. WHEN the owner promotes an older version and runs the command again THEN the server SHALL go back to that version.
5. A release SHALL NOT restart the database or interrupt a load.
6. IF an image can't be fetched THEN the server SHALL keep running the version it has, and tell the owner.
7. The owner SHALL be able to see which versions are running, and read the logs of each part. Old logs SHALL be removed before they fill the disk.

### Requirement 8: Low cost

**User story:** As the owner, I want to add the website for as little as possible.

**Acceptance criteria**

1. The running cost SHALL stay at about $26 a month before VAT, unless the owner agrees to more.
2. The public address SHALL cost nothing at the traffic expected of a personal project. The README SHALL say what would happen to the cost if traffic grew.

### Requirement 9: Removed

A list of steps and checks for applying the change. Removed by the owner on 2027-01-01.

---

## Decisions for the owner

### 1. How visitors reach the site

| Option | Extra cost | Own domain needed? | Notes |
| --- | --- | --- | --- |
| **A. Amazon CloudFront** *(recommended)* | $0 up to 1 TB and 10 million requests a month | No. It gives a free address ending in `cloudfront.net` | HTTPS is handled for us, and it keeps copies of files so the server does less. It can reach the server privately, with nothing open to the internet |
| B. Cloudflare Tunnel | $0 | Yes, managed by Cloudflare | Nothing open to the internet, but adds a second company and account |
| C. HTTPS on the server itself | $0 | Yes | Simple, but opens the server to the whole internet |

*To prove in the design stage:* AWS describes CloudFront's private connection for servers on a private network. Ours has a public address, which it needs for outgoing traffic, and AWS's guide doesn't say whether that matters. If it does, the fallback is to open one port to CloudFront's addresses only.

### 2. How to make the daily readings fast: moved to the API work

Agreed 2027-01-01: a small table of daily maximums, which the API reads. The API can only read the database, so something else has to create the table and update it after each load. The API work and this design need to agree on what does that.

### 3. How new versions reach the server: agreed

Agreed 2027-01-01: the owner releases by hand, with one command on the server after Promote.

### 4. Server size

*Recommended:* stay on the `t4g.small` and measure. A `t4g.medium` would add $13.73 a month, and is a one-line change.

---

## Needed before this can go live

1. `terraform apply` from `main` in this repository, so that the client's pipeline can push images
2. The `AWS_ACCOUNT_ID` secret in the client's GitHub repository, if it isn't there yet
3. The client's `feature/docker-image-ci` branch merged, which publishes its first image
4. **Promote** run once for the API and once for the client, to create their `stable` tags

None of these holds up the design.

## Found along the way: the archive has stopped

The job that saves each day's readings to S3 has failed since 28 December. It asks the Environment Agency for files dated 2027 instead of 2026, such as `2027-12-27`. The cause is one line in `RiverLevelsArchiver.java`: the date pattern `YYYY` gives the wrong year in the last days of December, and should be `yyyy`.

It should start working again by itself on 3 January, but 27 to 31 December 2026 would stay missing unless they are added by hand. The Environment Agency still had the files checked: 27 and 29 December. This is separate from the API and website, so it isn't covered here.

## Checked against

- The API, client and infrastructure code, the running server, the image repositories and the archive job's log
- [CloudFront's private connection to a server](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-vpc-origins.html)
- [CloudFront's free allowance](https://aws.amazon.com/blogs/aws/aws-free-tier-data-transfer-expansion-100-gb-from-regions-and-1-tb-from-amazon-cloudfront-per-month/)
- [Cloudflare Tunnel set-up](https://developers.cloudflare.com/tunnel/setup)

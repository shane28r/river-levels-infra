# Design: API and Website on the Server

**Feature:** `api-client-server`
**Stage:** 2 of 3 (Design). Approved 2027-01-01, with option A in section 2.
**Requirements:** [`requirements.md`](requirements.md), approved 2027-01-01

## 1. Overview

```mermaid
flowchart LR
  V["Visitor's browser"] -- HTTPS --> CF["CloudFront<br/>free cloudfront.net address"]
  CF -- "port 80, CloudFront only" --> C
  subgraph Server["The existing server"]
    C["client (nginx)"] -- "/api/" --> A["api"]
    A -- "read-only login" --> D[("db")]
    I["ingestor"] --> D
  end
```

| File | Change |
| --- | --- |
| `terraform/website.tf` (new) | CloudFront, and a fixed internet address for the server |
| `terraform/server.tf` | Lets CloudFront in on port 80, and puts the new files on the server |
| `terraform/server/compose.yaml` | Adds `api` and `client` |
| `terraform/server/create-api-login.sh` (new) | Creates the API's read-only database login |
| `terraform/server/start.sh` | Starts the API and client after the database |
| `terraform/server/site.sh` (new) | The `site` command: release, status and logs |
| `scripts/create-passwords.sh` | Adds the API's password |
| `terraform/outputs.tf` | Adds `site_url` |
| `README.md` | Releasing, costs and the new set-up steps |

The API and client code don't change. The daily graph speed-up is designed separately.

## 2. How visitors reach the site (`website.tf`)

CloudFront gives the site its address, its HTTPS certificate and a copy of its files close to visitors. `http://` is redirected to `https://`.

### Decision: how CloudFront reaches the server

The requirements suggested a private connection if it would work. AWS's guide shows it does work for a server like ours, but it has a drawback I hadn't found then.

| Option | Cost | What it means |
| --- | --- | --- |
| **A. One port, open only to CloudFront** *(recommended)* | $0 | The server gets a fixed address, and its firewall lets CloudFront in on port 80. Everyone else is refused |
| B. Private connection (a "VPC origin") | $0 | No port is open at all. But the connection is tied to one particular server, and AWS says it must be detached from the site before it can be changed. Here, editing any file in `terraform/server/` builds a new server, so each edit would mean rebuilding the connection too. AWS says that can take up to 15 minutes, with the site down |

With A, replacing the server leaves CloudFront alone, and the site returns as soon as the new server is ready. Its weaknesses are small for a public, read-only site:

- CloudFront is shared, so another AWS customer could point their own CloudFront at our server. They would see the same public pages.
- Traffic between CloudFront and the server isn't encrypted. It holds no passwords or personal accounts, only public pages and data.

### Settings

| Setting | Value | Why |
| --- | --- | --- |
| Fixed address | An Elastic IP | Costs the same as the address the server has now, and replaces it |
| Firewall | Port 80, from AWS's own list of CloudFront addresses | AWS keeps the list up to date |
| Caching | AWS's ready-made `UseOriginCacheControlHeaders-QueryStrings` | Obeys the caching times the API and nginx already send, and treats each search or date range as a separate page |
| Methods | `GET` and `HEAD` only | The site only reads |
| Compression | On | nginx doesn't compress replies to CloudFront, so CloudFront does it |
| Security headers | AWS's ready-made `SecurityHeadersPolicy` | Tells browsers to stay on HTTPS, among other things |
| Locations | Europe and North America | The cheapest group. Visitors elsewhere still get the site |

**A domain name later** needs a certificate and a few lines in `website.tf`. The images don't change.

**If traffic grew:** the first 1 TB and 10 million requests a month are free. After that AWS charges for use, and there is no automatic cut-off.

## 3. The containers (`compose.yaml`)

| | `api` | `client` |
| --- | --- | --- |
| Image | `river-levels/api:stable` | `river-levels/client:stable` |
| Reachable from | The client only | Port 80 on the server |
| Memory limit | 300 MB | 64 MB |
| Health check | `/health` | `/health` |
| If it crashes | Restarts | Restarts |

- **Networks.** The API goes on an internal Docker network, which has no route out of the server. This also stops it using the server's AWS permissions, which would otherwise let it read the database passwords. The client is on that network and the ordinary one, because it needs a public port.
- **When the database is down,** the client and API stay up. The site loads and shows its own errors.
- **Memory.** The API used 84 MB on the Mac when idle. The limits are starting points, and are checked during a load (section 8).

| Part | Memory |
| --- | --- |
| The server has | 1,840 MB, plus 1,024 MB of slower swap |
| Database, now | About 300 MB |
| Ingestor, at most, while loading | 1,000 MB |
| API and client, at most | 364 MB |

That leaves little spare during a load if everything reaches its limit at once. A load of one new day takes minutes, so some slowness then is acceptable.

## 4. The API's database login

`create-api-login.sh` runs each time the server starts, once the database is ready. It is safe to repeat, and works on the database we already have. It:

1. Creates a login called `api` if there isn't one, and sets its password.
2. Lets it read the tables in `river_levels`, including any the ingestor creates later. It can't change anything.
3. Limits it to 20 connections, and **stops any query after 10 seconds**.

The 10-second limit matters now. The website gives up on the daily graph after 10 seconds, but the database would carry on working for a visitor who has stopped waiting. A few visitors could then slow everything down. With the limit, the API answers with its normal "unavailable" error.

The password is made by `create-passwords.sh`, kept in Parameter Store beside the other two, and copied into memory (`/run`) when the server starts. The server's existing AWS permissions already cover it, so they don't change.

## 5. Starting up (`start.sh`)

```mermaid
flowchart TD
  P["Fetch the three passwords"] --> D["Start the database and wait for it"]
  D --> L["Create or update the API's login"]
  L --> W["Start the API and client"]
  W -- "fails" --> N["Log a warning. The database and ingestor carry on"]
```

A restart uses the images already on the server.

## 6. Releasing by hand (`site.sh`)

After **Promote** in GitHub, run `make connect`, then:

| Command | What it does |
| --- | --- |
| `site release` | Fetches both `stable` images, starts them, waits until they are healthy and shows their versions |
| `site status` | Shows what is running, its version and its memory use |
| `site log api` / `client` / `db` | Follows one part's log |

- The site is briefly unavailable while a container is swapped.
- Only the API and client are touched. The database and any load carry on.
- If either image can't be fetched, nothing changes and the command says so.
- If a new version isn't healthy, the command says so and how to go back: Promote the older version, then `site release`.

**One exception:** a brand-new server has no images, so it fetches whatever is `stable` then. If you have promoted a version but not released it, and then change the server's files, that version goes live.

## 7. What the plan will show

I ran a trial plan of sections 1 and 2 against the real account. It changed nothing. The result:

```
Plan: 5 to add, 2 to change, 2 to destroy.
```

- **The server is replaced**, because its files change. This is 1 of the 5 to add and 1 of the 2 to destroy.
- **The disk's connection is replaced**, which unplugs the data disk from the old server and plugs it into the new one. This is the other one to destroy. The disk itself isn't touched, and the readings stay.
- **The other 3 to add:** CloudFront, the fixed address, and the link between that address and the server.
- **2 to change:** the firewall, and the GitHub role. The role's change is the one already waiting in `main`, which lets the client's pipeline push images.

The database is off for about 5 minutes. Don't apply while a load is running.

### Order of work

1. Apply `main` as it is now. It should show only the GitHub role's change.
2. Merge the client's `feature/docker-image-ci` branch, with the `AWS_ACCOUNT_ID` secret in place.
3. Run **Promote** for the API and the client.
4. Run `./scripts/create-passwords.sh`, which adds the one new password.
5. Merge and apply this change.
6. Open the address from `terraform -chdir=terraform output site_url`.

If step 2 or 3 is late, the database and ingestor still start, and `site release` brings the site up afterwards.

## 8. Testing

**Before applying, on the Mac:** `make check`, then the same Compose file with a throwaway database, to check that:

1. The site loads, page links work when refreshed, and `/api/` returns data.
2. The API's login can read but not write, and a slow query is stopped after 10 seconds.
3. The API can't reach the internet or the server's AWS permissions.
4. `site release` swaps versions without restarting the database, and changes nothing when an image is missing.
5. The site still loads with the database stopped.

**After applying, on the server:**

1. The site opens over HTTPS, and `http://` redirects.
2. The server's own address refuses a direct connection.
3. `/health` shows the client's version only, and `/docs` shows the website, not the API's documentation.
4. Memory is watched while one day loads. If 2 GB isn't enough, I'll ask before changing the server size.

## 9. If something goes wrong

| Problem | What happens |
| --- | --- |
| A password is missing | The server keeps trying every 30 seconds until it has been created |
| There is no `stable` image | The site stays down, the database and ingestor run. Promote, then `site release` |
| The server is down or being replaced | CloudFront shows an error page, apart from files it still has copies of |
| The change needs undoing | Revert the commit and apply again. The readings stay on their disk |

## 10. Requirements covered

| Requirement | Section |
| --- | --- |
| 1 Runs on the existing server | 3, 5, 7 |
| 2 Public website over HTTPS | 2 |
| 3 Only the website is public | 2, 3 |
| 4 The API can only read | 4 |
| 6 Fits in memory | 3, 8 |
| 7 Releases by hand | 6 |
| 8 Low cost | 2 |

One wording change goes with section 6: requirement 7.2 says nothing changes on the server until you run the release command. A replaced server is the exception.

## Checked against

- [CloudFront's private connection: set-up and changes](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-vpc-origins.html)
- [CloudFront's free allowance](https://aws.amazon.com/blogs/aws/aws-free-tier-data-transfer-expansion-100-gb-from-regions-and-1-tb-from-amazon-cloudfront-per-month/)
- A trial plan against the real account, and the running server

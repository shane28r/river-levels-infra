# Implementation Plan: API and Website on the Server

**Feature:** `api-client-server`
**Stage:** 3 of 3 (Implementation Planning). Approved 2027-01-01.
**Inputs:** [`requirements.md`](requirements.md) and [`design.md`](design.md), both approved 2027-01-01. CloudFront reaches the server through one port that is open only to CloudFront (option A).

Each task lists the requirements it covers (`R2.1` means Requirement 2, criterion 1) and the tasks that must come first. Work happens on `feature/api-client-server`, branched from `main` at `7a7d426`. Nothing is committed, pushed or applied until Shane says so.

**Names other repositories rely on, so they mustn't change here alone:** the containers `api` and `db`, the API's port 8000, the client's port 8080, and the image repositories `river-levels/api` and `river-levels/client`.

**Not in this plan:** the daily graph speed-up, which Shane is handling separately.

---

## Build

- [x] **1. Add the API's password**
  - Add `api-password` to the list in `scripts/create-passwords.sh`. The two existing passwords are left alone.
  - Fetch it in `start.sh` and keep it in `/run/river-levels` with the others.
  - _Requirements: R4.4_
  - _Depends on: none_

- [x] **2. Create the API's database login**
  - New `terraform/server/create-api-login.sh`, safe to repeat: create the `api` login if it's missing, set its password, allow it to read the tables in `river_levels` now and in future, limit it to 20 connections, and stop its queries after 10 seconds.
  - The password never appears in a command line or a log.
  - _Requirements: R4.1 to R4.4_
  - _Depends on: 1_

- [x] **3. Add the API and client to Docker Compose**
  - In `compose.yaml`: both services, with the `stable` images, memory limits (300 MB and 64 MB), health checks, restarts and log limits.
  - The internal network for `db`, `api` and `client`. The API is on that one only. The client publishes port 80.
  - Confirm that each image contains what its health check needs.
  - _Requirements: R1.2, R1.3, R3.1, R3.2, R6.1, R7.1, R7.7_
  - _Depends on: 1_

- [x] **4. Start them with the server**
  - In `start.sh`: database first, then the login, then the API and client. If those two fail, log a warning and carry on.
  - _Requirements: R1.1, R1.4, R1.5, R4.2_
  - _Depends on: 2, 3_

- [x] **5. Add the `site` command**
  - New `terraform/server/site.sh`: `site release`, `site status` and `site log api|client|db`, written in the style of `ingest.sh`.
  - `release` never touches the database or ingestor, changes nothing if an image can't be fetched, and says how to go back if a new version isn't healthy.
  - _Requirements: R7.2 to R7.7_
  - _Depends on: 3_

- [x] **6. Put the new files on the server**
  - In `terraform/server.tf`: add the two scripts to `server_files`, and the two image addresses to `.env`.
  - Let CloudFront's address list in on port 80, and correct the comments that say nothing can connect.
  - _Requirements: R1.1, R3.2 to R3.4_
  - _Depends on: 2 to 5_

- [x] **7. Add CloudFront and the fixed address**
  - New `terraform/website.tf`, with the settings in design section 2. The data disk is attached only after the fixed address is in place, so that the set-up downloads aren't cut off.
  - `site_url` in `terraform/outputs.tf`.
  - _Requirements: R2.1 to R2.5, R3.3, R8.1, R8.2_
  - _Depends on: 6_

- [x] **8. Update the README**
  - What runs on the server, the layout table, the one-off set-up steps, releasing and rolling back, `site` commands, and costs, including what happens if traffic grows.
  - _Requirements: R7.2 to R7.4, R7.7, R8.2_
  - _Depends on: 1 to 7_

## Check

- [x] **9. Try it on the Mac**
  - Needs Docker Desktop running. Use the real API and client images with a throwaway database and made-up data.
  - Run the five "before applying" checks in design section 8.
  - _Requirements: R1.2, R1.3, R1.5, R2.3, R3.1, R3.2, R4.1 to R4.3, R7.3 to R7.6_
  - _Depends on: 1 to 5_

- [x] **10. Check the Terraform**
  - `make check` passes.
  - `make plan` destroys only the old server and the disk's connection, and never `aws_ebs_volume.data`. Otherwise it matches design section 7. If it differs, stop and tell Shane.
  - Search the changes for the account ID, bucket names and passwords. None should be there.
  - _Requirements: R1.4, R4.4, R8.1_
  - _Depends on: 6 to 8_

## Going live (Shane, or when Shane says so)

- [x] **11.** Apply `main` as it is now. Done 2027-01-01. It should change only the GitHub role, which lets the client's pipeline push images.
- [x] **12.** Merge the client's `feature/docker-image-ci` branch. Done 2027-01-01.
- [x] **13.** Publish the client's first image. Done 2027-01-01, as version `0.1.0-46`.
- [ ] **14.** Run **Promote** for the API and for the client.
- [ ] **15.** Commit, push, open the pull request and merge.
- [ ] **16.** Run `./scripts/create-passwords.sh`, which adds only the API's password.
- [ ] **17.** With no load running, apply from an up-to-date `main`, checking that the plan matches task 10.
- [ ] **18. Check the live site** with the four "after applying" checks in design section 8, including memory use during a one-day load.
  - _Requirements: R1.4, R2.1 to R2.4, R3.1 to R3.4, R6.2, R6.3_
  - _Depends on: 17_

Tasks 11 to 14 can be done at any time, and don't wait for the build.

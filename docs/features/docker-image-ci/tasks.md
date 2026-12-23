# Implementation Plan: AWS Side of Docker Image CI

**Feature:** `docker-image-ci`
**Stage:** 3 of 3 (Implementation Planning). Written 2026-12-23. Shane asked for implementation to follow straight on.
**Inputs:** [`requirements.md`](requirements.md) and [`design.md`](design.md), both approved 2026-12-23
**Status:** Tasks 1 to 6 done 2026-12-23. Not applied yet

Each task lists the requirements it covers (`R2.1` means Requirement 2, criterion 1) and the tasks that must come first. Work happens on `feature/docker-image-ci`, branched from `main` at `23be706`. Nothing is committed, pushed or applied until Shane says so.

**Names the API repository relies on, so they mustn't change here alone:** the role `river-levels-github-images`, the image repository `river-levels/api` and the region `eu-west-2`.

---

## Tasks

- [x] **1. Let `latest` and `stable` move**
  - In `terraform/ecr.tf`, set `image_tag_mutability` to `IMMUTABLE_WITH_EXCLUSION`, with one `image_tag_mutability_exclusion_filter` each for `latest` and `stable` (`filter_type = "WILDCARD"`, no `*`).
  - Replace the comment that says not to use `latest`.
  - _Requirements: R3.1 to R3.5_
  - _Depends on: none_

- [x] **2. Change the clean-up rules**
  - Priority 1: `tagPatternList = ["stable"]`, `imageCountMoreThan` 1, with a comment explaining that this is how ECR protects an image. Priority 2: untagged, 7 days. Priority 3: tagged `*`, keep 30.
  - Keep the existing comment about why the last rule counts tagged images only.
  - _Requirements: R4.1 to R4.4_
  - _Depends on: none_

- [x] **3. Add the GitHub login and role**
  - New `terraform/github.tf`: the identity provider (no thumbprint), the list of allowed `sub` values in `locals`, the trust rule (`StringEquals` on `aud` and `sub`), the role `${var.project_name}-github-images`, and its policy (design section 2).
  - Take the image repository ARNs from `aws_ecr_repository.this`, not from a typed name or wildcard.
  - Comments in plain words: what the provider is, and why the `sub` contains ID numbers.
  - _Requirements: R1.1 to R1.5, R2.1 to R2.4_
  - _Depends on: none_

- [x] **4. Add the output**
  - `github_images_role_arn` in `terraform/outputs.tf`.
  - _Requirements: R5.5_
  - _Depends on: 3_

- [x] **5. Update the README**
  - The opening paragraph (30 images, `stable` kept), the layout table (`github.tf`), and a short section on how GitHub logs in and how to add the `AWS_ACCOUNT_ID` secret to the API repository. No real account ID.
  - _Requirements: R5.4, R5.6_
  - _Depends on: 1 to 4_

- [x] **6. Check it**
  - `make check` passes.
  - `make plan` shows `6 to add, 3 to change, 3 to destroy`, and the only things destroyed are the three `aws_ecr_lifecycle_policy` resources. If it differs, stop and tell Shane.
  - Search the changes for a 12-digit number and the state bucket name. Neither should be there.
  - _Requirements: R5.1 to R5.4_
  - _Depends on: 5_

## After review (Shane, or when Shane says so)

- [ ] **7.** Commit, push, open the pull request and merge.
- [ ] **8.** Shane runs `terraform apply` from an up-to-date `main`, checking the plan matches task 6.
- [ ] **9.** Shane adds the `AWS_ACCOUNT_ID` secret to the API repository.
- [ ] **10.** Read-only check that all three repositories show the new tag setting and clean-up rules, and that the role exists.

# Design: AWS Side of Docker Image CI

**Feature:** `docker-image-ci`
**Stage:** 2 of 3 (Design). Approved 2026-12-23.
**Requirements:** [`requirements.md`](requirements.md), approved 2026-12-23 (Requirement 5.1 corrected during design, see section 5)

## 1. Overview

One new Terraform file, and small changes to the rest:

| File | Change |
| --- | --- |
| `terraform/github.tf` (new) | Lets GitHub log in, and defines what it can do once it has |
| `terraform/ecr.tf` | `latest` and `stable` can move, `stable` is never deleted, 30 images are kept |
| `terraform/outputs.tf` | Adds the role's ARN |
| `README.md` | Explains the login and the GitHub setting it needs |

```mermaid
sequenceDiagram
  participant W as GitHub workflow (main)
  participant G as GitHub
  participant A as AWS
  participant E as ECR
  W->>G: Who am I?
  G-->>W: Signed token: this repository, this branch
  W->>A: Here's my token, I'd like the role
  A->>A: Is it signed by GitHub? Is it the API repository's main branch?
  A-->>W: Temporary login (1 hour)
  W->>E: Push the image, move latest
```

## 2. Letting GitHub log in (`github.tf`)

Three pieces, in plain words:

1. **An identity provider** (`aws_iam_openid_connect_provider`): tells AWS to accept tokens signed by GitHub. An AWS account has one of these per provider, and this account has none yet. The provider's certificate thumbprint is optional in the version we use, so it is left out.
2. **A role** (`aws_iam_role`), named `river-levels-github-images`: the temporary identity GitHub takes on. Its trust rule says who may use it.
3. **A policy on the role** (`aws_iam_role_policy`): what the role may do.

### Who may use the role

Both of these must match exactly:

| Token field | Must equal |
| --- | --- |
| `aud` (who the token is for) | `sts.amazonaws.com` |
| `sub` (who is asking) | `repo:shane28r@36576001/river-levels-api@1500442231:ref:refs/heads/main` |

The numbers are GitHub's permanent IDs for the owner and the repository. They're public, and they mean that someone who later took over the name couldn't use the role. A pull request's token has a different `sub`, so it's refused.

The allowed `sub` values are a list in `locals`. Adding the client or ingestor later is one more line.

### What the role may do

| Permission | Where | Needed for |
| --- | --- | --- |
| `ecr:GetAuthorizationToken` | All (AWS doesn't allow it to be narrowed) | `docker login` |
| `ecr:BatchCheckLayerAvailability`, `InitiateLayerUpload`, `UploadLayerPart`, `CompleteLayerUpload`, `PutImage` | The three `river-levels/*` repositories | Pushing, and moving a tag |
| `ecr:BatchGetImage`, `ecr:DescribeImages` | The same three | Finding the image to promote |

The repositories are taken from the Terraform resources, not typed as a wildcard, so a new one is only covered when it's added here. There is no permission to delete images or change settings.

## 3. Tags that can move (`ecr.tf`)

`image_tag_mutability` changes from `IMMUTABLE` to `IMMUTABLE_WITH_EXCLUSION`, with two exceptions: `latest` and `stable`. AWS calls the filter type `WILDCARD`, but with no `*` in it, each one matches only that exact tag.

It applies to all three repositories, because they share one resource block.

## 4. Clean-up (`ecr.tf`)

| Priority | Rule | Why |
| --- | --- | --- |
| 1 | Images tagged `stable`: delete if there is more than 1 | Never deletes anything, as only one image can be `stable` |
| 2 | Untagged images: delete after 7 days | As now |
| 3 | Tagged images: keep the 30 newest | Was 10 |

Rule 1 looks odd, but it's how an image is protected. ECR has no "keep" rule. Instead, an image that matches one rule can't be deleted by a later rule, so matching rule 1 shields `stable` from rule 3. The code will have a comment saying so.

A trial build of the API image was 69 MB compressed, so 30 of them is about 2 GB at most. It should be less in practice, because images share layers.

## 5. What the plan will show

I ran a trial plan of this design against the real account. It is read-only and changed nothing. The result:

```
Plan: 6 to add, 3 to change, 3 to destroy.
```

- **3 to change:** the image repositories, updated in place.
- **3 to destroy, and 3 of the 6 to add:** the clean-up rules. The AWS provider can't edit one, so it deletes the old rule and creates the new one. No image is touched, and the repositories are still empty.
- **The other 3 to add:** the identity provider, the role and its policy.

This is why Requirement 5.1 was corrected: it had said that nothing would be replaced.

## 6. Output and GitHub setup

- `github_images_role_arn` is a new output. It includes the 12-digit AWS account ID.
- The API repository needs one GitHub secret, `AWS_ACCOUNT_ID`. The region and role name aren't secret, so they go in the workflow file.

You add the secret yourself, on the API repository's **Settings → Secrets and variables → Actions** page.

## 7. If something goes wrong

| Problem | What happens |
| --- | --- |
| The trust rule doesn't match | The push step fails with "Not authorized to perform sts:AssumeRoleWithWebIdentity". Nothing is pushed |
| The API pipeline is merged before this is applied | The checks pass, the push step fails. Re-run it after applying |
| The change needs undoing | Revert the commit and apply again. Existing images and tags stay |

## 8. Testing

1. `make check`, locally and in CI.
2. `make plan`, compared with section 5.
3. After applying, the read-only `aws ecr describe-repositories` shows the new tag setting.
4. The real test is the API's first merge to `main`, which logs in and pushes.

## 9. Requirements covered

| Requirement | Section |
| --- | --- |
| 1 Log in without a stored key | 2 |
| 2 Role can only push river levels images | 2 |
| 3 Only `latest` and `stable` can move | 3 |
| 4 Clean-up | 4 |
| 5 A safe change | 5, 6, 8 |

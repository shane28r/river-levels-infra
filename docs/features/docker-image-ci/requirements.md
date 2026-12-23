# Requirements: AWS Side of Docker Image CI

**Feature:** `docker-image-ci`
**Stage:** 1 of 3 (Requirements). Approved 2026-12-23.
**Builds on:** the ECR repositories in `terraform/ecr.tf`, already merged and created in AWS
**Pairs with:** `docker-image-ci` in the `river-levels-api` repository, which builds the images. This part goes first: GitHub can't push until it has been applied.

## Introduction

GitHub Actions is going to build the API's Docker image and push it to ECR. Three things in AWS need to change for that:

1. **Let GitHub log in.** AWS will trust GitHub's own proof of which repository and branch a workflow is running from, and hand back a login that expires by itself. This is called OIDC. It means no AWS key is stored in GitHub.
2. **Let two tags move.** Every tag is locked today. `latest` and `stable` need to move from one image to another, while tags such as `1.4.0-42` stay locked.
3. **Don't delete images still in use.** The clean-up rule keeps the 10 newest images. `stable` can sit on an older image, and that one must be kept.

### In scope

- The GitHub login (an OIDC provider) and one role, shared by all the river levels image pipelines. Only the API repository can use it for now
- Tag rules and clean-up rules for all three image repositories, so they stay the same as each other
- A Terraform output for the role, and README updates

### Out of scope

- Letting the client and ingestor GitHub repositories use the role (one line each, added when their pipelines are built)
- A server, and its permission to pull images
- Running Terraform from GitHub Actions: `terraform apply` stays a manual step

---

## Requirements

### Requirement 1: GitHub can log in without a stored key

**User story:** As the owner of the AWS account, I want GitHub to use a temporary login, so that there is no long-lived key to leak or rotate.

**Acceptance criteria**

1. WHEN a workflow runs on the `main` branch of `shane28r/river-levels-api` THEN it SHALL be able to get a temporary login for the role.
2. IF the workflow is running from another branch, a pull request, a fork or a different repository THEN AWS SHALL refuse the login.
3. The rule SHALL match the exact repository and branch, with no wildcards.
4. The rule SHALL use GitHub's newer identity format, which includes the permanent ID numbers of the owner and the repository. GitHub uses it for repositories created after 15 July 2026, and this one was created on 17 December 2026. The older name-only format, which many guides still show, would be refused.
5. No AWS access key or IAM user SHALL be created.

### Requirement 2: The role can only push river levels images

**User story:** As the owner of the AWS account, I want the role to do one job, so that a mistake or a compromised workflow can't reach anything else.

**Acceptance criteria**

1. The role SHALL be able to push images to the `river-levels/api`, `river-levels/client` and `river-levels/ingestor` image repositories, read the images there, and move tags that aren't locked. Promoting an image needs all three.
2. The role SHALL NOT be able to reach any other image repository or any other AWS service.
3. The role SHALL NOT be able to delete images, or change a repository's settings.
4. The one permission AWS doesn't allow to be limited to particular repositories, getting an ECR login token, SHALL be the only exception to rule 2.

### Requirement 3: Only `latest` and `stable` can move

**User story:** As the operator, I want version tags to be permanent, so that `1.4.0-42` always means the same build.

**Acceptance criteria**

1. WHEN an image is pushed with a `latest` or `stable` tag that already exists THEN ECR SHALL move the tag to the new image.
2. WHEN an image is pushed with any other tag that already exists THEN ECR SHALL refuse it.
3. The exceptions SHALL be exactly `latest` and `stable`, so that a tag such as `stable-2` stays locked.
4. The rule SHALL be the same for the API, client and ingestor repositories.
5. The comment in `ecr.tf` that says not to use `latest` SHALL be updated to match.

### Requirement 4: Clean-up keeps what's needed

**User story:** As the operator, I want old images removed without losing the one that's running or the one I'd roll back to.

**Acceptance criteria**

1. The clean-up SHALL never delete the image tagged `stable`, however old it is.
2. The clean-up SHALL keep the newest tagged images, up to the number in decision 1.
3. Untagged images SHALL still be deleted after 7 days.
4. The rules SHALL be the same for all three repositories.

### Requirement 5: A safe change

**User story:** As someone new to Terraform, I want this change to be easy to check before I apply it, so that I can type `yes` with confidence.

**Acceptance criteria**

1. The plan SHALL NOT destroy or replace an image repository, a role or anything holding data. The three image repositories SHALL be updated in place. The three clean-up rules SHALL be the only things replaced: the AWS provider can't edit one in place, so it deletes the rule and creates the new one. They hold no data. *(Corrected during design, after a trial plan.)*
2. `make check` SHALL pass, still without AWS credentials.
3. The change SHALL work with the AWS provider version already in use, 6.75.
4. The AWS account ID and the state bucket name SHALL NOT appear in the repository.
5. Terraform SHALL output the role's full name (its ARN), which includes the account ID that the API repository's GitHub settings need.
6. The README SHALL explain what was added, and how to give GitHub that value.

---

## Decisions (agreed 2026-12-23)

1. **How many images to keep.** *Agreed:* raise it from 10 to 30. Only the current `stable` image is protected, so the previous one loses its protection as soon as you promote. If you promote after more than 10 merges, the version you'd roll back to could be deleted within a day. Keeping 30 makes that unlikely, though it isn't a guarantee, and costs a little more storage.

2. **One shared role, not one per image repository.** *Agreed:* one. It's less to set up and look after. The trade-off is that a pipeline in one GitHub repository could push to another's image repository, which is acceptable while one person owns them all.

## Checked against

- [ECR tag locking and exceptions](https://docs.aws.amazon.com/AmazonECR/latest/userguide/image-tag-mutability.html)
- [How ECR clean-up rules are applied](https://docs.aws.amazon.com/AmazonECR/latest/userguide/LifecyclePolicies.html): an image matched by one rule can't be deleted by a lower-priority one, which is how `stable` can be protected
- [GitHub's OIDC identity format](https://docs.github.com/en/actions/reference/security/oidc)
- The tag exceptions setting is in the 6.75.0 AWS provider's own schema

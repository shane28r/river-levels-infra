TF := terraform -chdir=terraform

.PHONY: init format check plan

# Connects to the remote state bucket. Needs AWS credentials and terraform/backend.hcl.
init:
	$(TF) init -backend-config=backend.hcl

format:
	$(TF) fmt -recursive

# Needs no AWS credentials. Uses its own data directory so it leaves `make init` alone.
check: export TF_DATA_DIR = .terraform/check
check:
	$(TF) fmt -check -recursive -diff
	$(TF) init -backend=false -input=false -lockfile=readonly
	$(TF) validate

# Shows what would change. Needs AWS credentials.
plan:
	$(TF) plan

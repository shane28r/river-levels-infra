TF := terraform -chdir=terraform

.PHONY: init format check plan connect database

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

# Opens a command line on the server. Needs the Session Manager plugin.
connect:
	aws ssm start-session --region eu-west-2 --target "$$($(TF) output -raw server_id)"

# Makes the server's database reachable at localhost:5433 until you press Ctrl+C.
database:
	aws ssm start-session --region eu-west-2 --target "$$($(TF) output -raw server_id)" \
		--document-name AWS-StartPortForwardingSession \
		--parameters portNumber=5432,localPortNumber=5433

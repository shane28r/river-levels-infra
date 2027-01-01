# The server that runs the website, API, PostgreSQL and ingestor, using the files in the server
# folder. Only CloudFront can connect to it, on port 80. See "The server" in the README.

locals {
  # Where scripts/create-passwords.sh saves the database passwords.
  password_path = "/${var.project_name}/db"

  archive_bucket_arn = "arn:aws:s3:::${var.archive_bucket}"

  # The files written to the server the first time it starts.
  server_files = {
    "/opt/river-levels/compose.yaml"                  = { mode = "0644", content = file("${path.module}/server/compose.yaml") }
    "/opt/river-levels/create-api-login.sh"           = { mode = "0755", content = file("${path.module}/server/create-api-login.sh") }
    "/opt/river-levels/create-ingestor-login.sh"      = { mode = "0755", content = file("${path.module}/server/create-ingestor-login.sh") }
    "/opt/river-levels/daily-maximums.sql"            = { mode = "0644", content = file("${path.module}/server/daily-maximums.sql") }
    "/opt/river-levels/run-ingestor.sh"               = { mode = "0755", content = file("${path.module}/server/run-ingestor.sh") }
    "/opt/river-levels/setup.sh"                      = { mode = "0755", content = file("${path.module}/server/setup.sh") }
    "/opt/river-levels/start.sh"                      = { mode = "0755", content = file("${path.module}/server/start.sh") }
    "/opt/river-levels/stop-ingestor.sh"              = { mode = "0755", content = file("${path.module}/server/stop-ingestor.sh") }
    "/usr/local/bin/ingest"                           = { mode = "0755", content = file("${path.module}/server/ingest.sh") }
    "/usr/local/bin/site"                             = { mode = "0755", content = file("${path.module}/server/site.sh") }
    "/etc/systemd/system/river-levels.service"        = { mode = "0644", content = file("${path.module}/server/river-levels.service") }
    "/etc/systemd/system/river-levels-ingest.service" = { mode = "0644", content = file("${path.module}/server/river-levels-ingest.service") }
    "/etc/systemd/system/river-levels-ingest.timer"   = { mode = "0644", content = file("${path.module}/server/river-levels-ingest.timer") }
    "/etc/systemd/journald.conf.d/river-levels.conf"  = { mode = "0644", content = "[Journal]\nSystemMaxUse=500M\n" }
    "/opt/river-levels/docker/config.json"            = { mode = "0644", content = jsonencode({ credHelpers = { (local.image_registry) = "ecr-login" } }) }

    # Settings the scripts and Docker Compose read. No passwords here.
    "/opt/river-levels/.env" = {
      mode    = "0644"
      content = <<-EOT
        AWS_REGION=${var.aws_region}
        ARCHIVE_BUCKET=${var.archive_bucket}
        INGESTOR_IMAGE=${aws_ecr_repository.this["ingestor"].repository_url}:stable
        API_IMAGE=${aws_ecr_repository.this["api"].repository_url}:stable
        CLIENT_IMAGE=${aws_ecr_repository.this["client"].repository_url}:stable
        PASSWORD_PATH=${local.password_path}
        DATA_VOLUME_ID=${aws_ebs_volume.data.id}
      EOT
    }
  }

  image_registry = split("/", aws_ecr_repository.this["ingestor"].repository_url)[0]
}

# The network every AWS account starts with. Terraform only looks it up.
data "aws_subnet" "server" {
  availability_zone = "${var.aws_region}a"
  default_for_az    = true
}

# The newest Amazon Linux 2023 for ARM processors.
data "aws_ssm_parameter" "amazon_linux" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

# Lets in CloudFront only, and only to the website. The description below is out of date, but AWS
# can't change a description without replacing the whole firewall.
resource "aws_security_group" "server" {
  name        = "${var.project_name}-server"
  description = "Lets the server connect out, and nothing connect in"
  vpc_id      = data.aws_subnet.server.vpc_id

  ingress {
    description     = "The website, from CloudFront only"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    prefix_list_ids = [data.aws_ec2_managed_prefix_list.cloudfront.id]
  }

  egress {
    description = "Anywhere"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Holds the database files. It is separate so that the server can be replaced without
# losing data. It can be made bigger later, but never smaller.
resource "aws_ebs_volume" "data" {
  availability_zone = data.aws_subnet.server.availability_zone
  size              = var.data_disk_gb
  type              = "gp3"
  encrypted         = true

  tags = { Name = "${var.project_name}-data" }

  # Terraform refuses any change that would delete the disk.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_volume_attachment" "data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data.id
  instance_id = aws_instance.server.id

  # Shuts PostgreSQL down properly before the disk is unplugged.
  stop_instance_before_detaching = true

  # The server waits for this disk before it downloads anything. Giving it the fixed address first
  # means that the change of address can't cut a download off.
  depends_on = [aws_eip_association.server]
}

resource "aws_instance" "server" {
  ami                         = data.aws_ssm_parameter.amazon_linux.insecure_value
  instance_type               = var.server_type
  subnet_id                   = data.aws_subnet.server.id
  vpc_security_group_ids      = [aws_security_group.server.id]
  iam_instance_profile        = aws_iam_instance_profile.server.name
  associate_public_ip_address = true

  # Changing any of the server's files builds a new server. The data disk moves across.
  user_data_replace_on_change = true
  user_data_base64 = base64gzip("#cloud-config\n${yamlencode({
    write_files = [for path, file in local.server_files : {
      path        = path
      permissions = file.mode
      content     = file.content
    }]
    runcmd = ["/opt/river-levels/setup.sh"]
  })}")

  root_block_device {
    volume_type = "gp3"
    volume_size = 10
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
    # 2 lets the ingestor use the server's permissions from inside its container.
    http_put_response_hop_limit = 2
  }

  # Lets a long load run at full speed instead of being slowed down, for a few pence.
  credit_specification {
    cpu_credits = "unlimited"
  }

  tags = { Name = "${var.project_name}-server" }

  # Amazon releases a new image every few weeks. Without this, each one would replace the server.
  lifecycle {
    ignore_changes = [ami]
  }
}

# What the server is allowed to do in AWS.
resource "aws_iam_role" "server" {
  name        = "${var.project_name}-server"
  description = "Used by the river levels server"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_instance_profile" "server" {
  name = "${var.project_name}-server"
  role = aws_iam_role.server.name
}

data "aws_iam_policy_document" "server" {
  # Needed to log in from your Mac with Session Manager. AWS doesn't allow these to be
  # limited to one server.
  statement {
    sid = "SessionManager"
    actions = [
      "ssm:UpdateInstanceInformation",
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "ReadOwnPasswords"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.password_path}/*"]
  }

  statement {
    sid       = "ReadArchive"
    actions   = ["s3:GetObject"]
    resources = ["${local.archive_bucket_arn}/*"]
  }

  # Also makes S3 say "not found" for a missing file, instead of "access denied".
  statement {
    sid       = "ListArchive"
    actions   = ["s3:ListBucket"]
    resources = [local.archive_bucket_arn]
  }

  # AWS doesn't allow this one to be limited to a repository.
  statement {
    sid       = "LogInToEcr"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "FetchImages"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [for repository in aws_ecr_repository.this : repository.arn]
  }
}

data "aws_caller_identity" "current" {}

resource "aws_iam_role_policy" "server" {
  name   = "server"
  role   = aws_iam_role.server.id
  policy = data.aws_iam_policy_document.server.json
}

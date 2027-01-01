# The public website address. CloudFront gives the site a free HTTPS address, keeps copies of its
# files close to visitors, and passes everything else on to the server.

# A fixed internet address, so that CloudFront can still find the server after it is replaced.
# It costs the same as the temporary address it takes the place of.
resource "aws_eip" "server" {
  domain = "vpc"

  tags = { Name = "${var.project_name}-server" }
}

resource "aws_eip_association" "server" {
  allocation_id = aws_eip.server.id
  instance_id   = aws_instance.server.id
}

# AWS's own list of the addresses CloudFront connects from. AWS keeps it up to date.
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

# Ready-made settings from AWS. This one keeps copies for as long as the API and nginx say, and
# treats each search or date range as a separate page.
data "aws_cloudfront_cache_policy" "website" {
  name = "UseOriginCacheControlHeaders-QueryStrings"
}

# Ready-made settings from AWS. This one tells browsers to stay on HTTPS, among other things.
data "aws_cloudfront_response_headers_policy" "website" {
  name = "Managed-SecurityHeadersPolicy"
}

resource "aws_cloudfront_distribution" "website" {
  comment         = "River levels website"
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2and3"
  price_class     = "PriceClass_100" # Europe and North America, the cheapest group.

  origin {
    origin_id   = "server"
    domain_name = aws_eip.server.public_dns

    custom_origin_config {
      http_port              = 80
      https_port             = 443 # Has to be set, but isn't used.
      origin_protocol_policy = "http-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  default_cache_behavior {
    target_origin_id           = "server"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.website.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.website.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # The free address ending in cloudfront.net. Our own domain name would need a certificate here.
  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

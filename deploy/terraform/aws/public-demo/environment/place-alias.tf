# Public aliases can live in another account's zone. Request the certificates
# here, expose their CNAMEs to that zone's owner, then wait for issuance before
# changing either listener. Keep the original certificates and DNS serving.
locals {
  place_alias_enabled  = local.place && var.place_public_alias != null
  place_alias_attached = local.place && try(var.place_public_alias.attach_certificates, false)
  # A live hostname may already serve directly from a separately owned CDN.
  place_alias_live_certificate = local.place_alias_enabled && local.place_live && try(var.place_public_alias.prepare_live_certificate || var.place_public_alias.live_alias, false)
}

resource "aws_acm_certificate" "place_public_alias" {
  count             = local.place_alias_enabled ? 1 : 0
  domain_name       = var.place_public_alias.hostname
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "place_public_alias" {
  count           = local.place_alias_attached ? 1 : 0
  certificate_arn = aws_acm_certificate.place_public_alias[0].arn
}

resource "aws_lb_listener_certificate" "place_public_alias" {
  count           = local.place_alias_attached ? 1 : 0
  listener_arn    = module.aspen.https_listener_arn
  certificate_arn = aws_acm_certificate_validation.place_public_alias[0].certificate_arn
}

resource "aws_acm_certificate" "place_live_public_alias" {
  count                     = local.place_alias_live_certificate ? 1 : 0
  provider                  = aws.us_east_1
  domain_name               = "live.${var.place_public_alias.hostname}"
  subject_alternative_names = [local.place_live_host]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "place_live_public_alias" {
  count           = local.place_alias_attached && local.place_alias_live_certificate ? 1 : 0
  provider        = aws.us_east_1
  certificate_arn = aws_acm_certificate.place_live_public_alias[0].arn
}

output "place_public_alias_validation" {
  description = "Public validation CNAMEs for the new Place and live canvas hostnames. The legacy live hostname already has a validation record in this stack."
  value = {
    for record in flatten([
      for cert in concat(aws_acm_certificate.place_public_alias, aws_acm_certificate.place_live_public_alias) :
      tolist(cert.domain_validation_options)
      ]) : record.domain_name => {
      name  = record.resource_record_name
      type  = record.resource_record_type
      value = record.resource_record_value
    } if record.domain_name != local.place_live_host
  }
}

# OpenPencil Cloud secrets, read through External Secrets; see
# kubernetes/apps/ai/openpencil/app/externalsecret.yaml. The GitHub sign-in
# credentials are added to Bitwarden by hand.

# Alphanumeric, so that it needs no escaping in a connection URL.
resource "random_password" "openpencil_pg_password" {
  length  = 48
  special = false
}

resource "bitwarden-secrets_secret" "openpencil_pg_password" {
  key        = "OPENPENCIL_PG_PASSWORD"
  value      = random_password.openpencil_pg_password.result
  note       = "OpenPencil Postgres role password"
  project_id = var.bw_project_id
}

# Alphanumeric, so that it needs no escaping in a connection URL.
resource "random_password" "openpencil_auth_secret" {
  length  = 48
  special = false
}

resource "bitwarden-secrets_secret" "openpencil_auth_secret" {
  key        = "OPENPENCIL_AUTH_SECRET"
  value      = random_password.openpencil_auth_secret.result
  note       = "OpenPencil session signing secret"
  project_id = var.bw_project_id
}

# Alphanumeric, so that it needs no escaping in a connection URL.
resource "random_password" "openpencil_s3_secret_key" {
  length  = 48
  special = false
}

resource "bitwarden-secrets_secret" "openpencil_s3_secret_key" {
  key        = "OPENPENCIL_S3_SECRET_KEY"
  value      = random_password.openpencil_s3_secret_key.result
  note       = "OpenPencil RustFS user secret key"
  project_id = var.bw_project_id
}

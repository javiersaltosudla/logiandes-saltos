# Tarea 3: bucket del repositorio de pgBackRest (respaldos completos, diferenciales y WAL).
# Vive en bootstrap para que sobreviva a "tofu destroy" del entorno dev: en la Tarea 4 el
# repositorio se migrara al almacenamiento definitivo (MinIO) y se verificara su integridad.
# pgBackRest cifra el contenido en el cliente (aes-256-cbc); S3 agrega cifrado en reposo.

resource "aws_s3_bucket" "pgbackrest" {
  bucket        = "logiandes-pgbackrest-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.force_destroy

  tags = { Component = "pgbackrest" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "pgbackrest" {
  bucket = aws_s3_bucket.pgbackrest.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "pgbackrest" {
  bucket = aws_s3_bucket.pgbackrest.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "pgbackrest" {
  bucket = aws_s3_bucket.pgbackrest.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenegarSinTLS"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource = [
        aws_s3_bucket.pgbackrest.arn,
        "${aws_s3_bucket.pgbackrest.arn}/*",
      ]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.pgbackrest]
}

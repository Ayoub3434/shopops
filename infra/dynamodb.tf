# Shopping-cart table used by the 'carts' microservice.
# Schema required by the AWS retail-store carts service: hash key "id" + GSI on "customerId".
resource "aws_dynamodb_table" "carts" {
  name         = "${var.project}-carts"
  billing_mode = "PAY_PER_REQUEST" # no idle cost
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  global_secondary_index {
    name            = "idx_global_customerId"
    hash_key        = "customerId"
    projection_type = "ALL"
  }
}

# Incident log written by the Lambda function.
resource "aws_dynamodb_table" "incidents" {
  name         = "${var.project}-incidents"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }
}

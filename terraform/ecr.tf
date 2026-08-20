resource "aws_ecr_repository" "web" {
  name = local.ecr_repository_name
  # Immutable tags force the deployment workflow to create a new image for each
  # Git SHA instead of silently moving an existing release pointer.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    # Scan findings are advisory here; production pipelines can add a policy
    # gate without changing the image publishing shape.
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = local.common_tags
}

resource "aws_ecr_lifecycle_policy" "web" {
  repository = aws_ecr_repository.web.name

  # Keep rollback candidates without letting a small reference account grow an
  # unbounded image store.
  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep the most recent 30 images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 30
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

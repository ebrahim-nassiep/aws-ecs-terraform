variable "region" {
  type    = string
  default = "af-south-1"
}

variable "name" {
  type    = string
  default = "sample-dev"
}

variable "image" {
  type    = string
  default = "public.ecr.aws/nginx/nginx:stable"
}

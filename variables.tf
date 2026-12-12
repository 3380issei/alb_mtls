variable "aws_region" {
  type        = string
  description = "デプロイ先リージョン。Trust Store と S3 は同一リージョン必須。"
  default     = "ap-northeast-1"
}

variable "aws_profile" {
  type        = string
  default     = null
  description = "AWS CLI のプロファイル名。null なら AWS_PROFILE / 環境変数 / デフォルト認証チェーンを使う。"
}

variable "name_prefix" {
  type        = string
  description = "ALB / Trust Store などの名前の接頭辞。"
  default     = "alb-mtls"
}

variable "vpc_cidr" {
  type        = string
  description = "実験用 VPC の CIDR。"
  default     = "10.0.0.0/16"
}

variable "allowed_cidr" {
  type        = string
  default     = null
  description = "ALB:443 を許可する CIDR。null なら apply 実行元のグローバル IP/32。"
}

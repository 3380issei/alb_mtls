output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "allowed_cidr" {
  description = "ALB セキュリティグループで許可した CIDR。"
  value       = local.allowed_cidr
}

output "curl_success" {
  value = "curl -kv --cert certs/client.crt --key certs/client.key https://${aws_lb.this.dns_name}"
}

output "curl_without_client_cert" {
  value = "curl -kv https://${aws_lb.this.dns_name}"
}

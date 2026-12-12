# ALB mTLS lab

Application Load Balancer の mTLS（Verify mode）を、バックエンドなしで試す最小構成です。

- OpenSSL で CA / クライアント証明書 / サーバー証明書をローカル生成
- CA を S3 → ALB Trust Store に登録
- HTTPS リスナーでクライアント証明書を検証し、固定レスポンス `mTLS success!` を返す

ECS や EC2 は使いません。既存 VPC や ACM 証明書も不要です。

## 公開してよいもの / いけないもの

| 載せてよい | 載せない |
|---|---|
| Terraform コード、証明書生成スクリプト、README | `terraform.tfstate`（アカウント ID、ARN、インポートした秘密鍵が入る） |
| `terraform.tfvars.example` | `terraform.tfvars`（環境固有の値） |
| | `certs/*.key` と生成済み証明書一式 |

ALB のパブリック IP / DNS 自体は「秘密情報」ではありませんが、インターネットに出ている実験用エンドポイントです。このリポジトリではセキュリティグループを **apply 実行元のグローバル IP** に絞っています。実験が終わったら必ず `terraform destroy` してください。

## 必要環境

- Terraform >= 1.5
- AWS 認証。default プロファイルが無効なときは次のいずれか:
  - `export AWS_PROFILE=your-profile`
  - `terraform.tfvars` に `aws_profile = "your-profile"`（このファイルは gitignore 済み）
- OpenSSL
- 権限の目安: VPC / ALB / ACM import / S3 / Trust Store の作成

ALB は時間課金です。置きっぱなしにしないこと。

## 手順

```bash
git clone <this-repo>
cd alb_mtls

./scripts/generate-certs.sh

cp terraform.tfvars.example terraform.tfvars
# aws_profile を自分のプロファイル名に書き換えるか、AWS_PROFILE を export する

terraform init
terraform apply
terraform output
```

`certs/ca.crt` が無いと plan が失敗します。先に証明書生成スクリプトを実行してください。

### curl

```bash
# 正常系: HTTP/2 200 / mTLS success!
curl -kv --cert certs/client.crt --key certs/client.key \
  "https://$(terraform output -raw alb_dns_name)"

# 異常系: クライアント証明書なし → 接続リセット
curl -kv "https://$(terraform output -raw alb_dns_name)"
```

`-k` は自己署名の **サーバー証明書** 検証をスキップするだけです。ALB 側のクライアント証明書検証には影響しません。

```bash
terraform destroy
```

## 構成のポイント

`aws_lb_listener` の `mutual_authentication` が Verify mode です。

```hcl
mutual_authentication {
  mode            = "verify"
  trust_store_arn = aws_lb_trust_store.this.arn
}
```

確認してほしいこと:

1. ALB は HTTP を受け取る前、TLS ハンドシェイクでクライアント証明書を検証する
2. Trust Store に載せるのはクライアント証明書ではなく発行元 CA
3. クライアントの秘密鍵は手元にだけあり、ALB に送らない（`CERT verify` で所持を証明する）

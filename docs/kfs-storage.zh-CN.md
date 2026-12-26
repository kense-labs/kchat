# KFS 文件存储

KChat 服务端默认使用 [KFS](https://github.com/kense-labs/kfs) 的 S3 兼容接口保存附件、头像和通用文件。文件内容不会写入 kchat 容器的本地文件系统，`local_files` 表只保存文件 ID、应用、上传者和大小等元数据。

## 必需配置

connect 服务启动前注入以下环境变量。生产环境建议通过 Kubernetes Secret 注入全部凭据。

```text
KCHAT_KFS_ENDPOINT=http://kfs:9000
KCHAT_KFS_BUCKET=kchat
KCHAT_KFS_REGION=us-east-1
KCHAT_KFS_ACCESS_KEY=<KFS access key>
KCHAT_KFS_SECRET_KEY=<KFS secret key>
```

KChat 对每个对象使用隔离前缀。应用、会话范围和文件键会形成如下对象键。

```text
kchat/<hex(app_key)>/<hex(scope)>/<file_key>
```

上传和下载均使用 AWS SigV4 签名。服务端限制单对象不超过 8 MiB，并拒绝元数据地址作为 KFS 端点。KFS 未配置时上传会失败关闭，避免静默写入错误目录。

## 本地开发

只有显式设置下面的变量才会启用本地存储。

```text
KCHAT_STORAGE_BACKEND=local
```

本地模式用于离线开发和迁移验证。生产环境不要设置这个变量。

## K3s

`deploy/k3s/kfs.patch.yaml` 使用名为 `kchat-kfs` 的 Secret 注入配置。创建 Secret 后执行：

```sh
kubectl -n kchat apply -f deploy/k3s/kfs.patch.yaml
```

Secret 需要包含 `endpoint`、`bucket`、`region`、`access_key` 和 `secret_key` 五个键。部署后查看 `kchat-connect` 日志，确认出现 `KFS object storage configured`。

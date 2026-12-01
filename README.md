# PPanel Stable Installer

Debian 12 / Debian 13 中文安装器，适配官方新版独立前后端架构。

## 固定候选版本

- 后端：`ppanel/ppanel-server:1.21.7`（官方 backend README 当前说明 LTS 对应版本）
- 前端：官方 `perfect-panel/frontend` Release `v1.24.0`，使用 `with-api` 构建包并校验 SHA-256
- 数据库：PostgreSQL 16.16
- 缓存：Redis 7.4.12 (Bookworm)
- HTTPS：Caddy 2.11.9

前后端上游未提供逐版本兼容矩阵。CI 已验证后端启动、健康状态、官方前端文件、Caddy HTTP 路由以及数据库备份/恢复数据完整性，但这不等于完整的真实用户业务验收。

## 安装

将以下三个域名的 A/AAAA 记录解析到新服务器的公网 IP，开放公网 TCP 80/443：

- 管理端：`admin.258158.xyz`
- API：`api.258158.xyz`
- 用户登录面板：`jokercloud.258158.xyz`

安装器会按以上域名生成 Caddy 站点配置并自动申请 HTTPS 证书。请确保三个域名均解析正确，且没有代理/CDN 配置阻止 ACME HTTP-01 验证。

执行：

```bash
curl -fsSL https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main/install.sh | sudo bash
```

安装器仅支持 Debian 12/13、amd64/arm64。数据库和 Redis 不发布公网端口；后端仅绑定本机回环地址。

## 备份

以 root 执行：

```bash
sudo /opt/ppanel/scripts/backup.sh
```

默认备份保存在 `/opt/ppanel/backups`，包含 PostgreSQL 自定义格式逻辑备份及部署配置/前端文件归档，生成 SHA-256 校验文件。备份含有数据库个人数据、密钥和密码，必须复制到加密的异机存储，并设置保留策略。Redis 作为缓存/会话层未纳入备份；恢复后可能要求用户重新登录。

## 恢复

恢复会停止服务并**覆盖当前数据库和配置**。先确认备份完整、版本兼容，并将备份文件放在安全位置：

```bash
sudo /opt/ppanel/scripts/restore.sh /path/to/ppanel-YYYYMMDDTHHMMSSZ.dump /path/to/ppanel-YYYYMMDDTHHMMSSZ.tar.gz
```

脚本会要求输入 `RESTORE` 才继续。恢复后必须人工验证后端 readiness、Caddy HTTPS、管理员登录和关键业务流程。恢复操作应先在预生产环境演练。

## 运维

```bash
cd /opt/ppanel
docker compose ps
docker compose logs -f ppanel
docker compose logs -f caddy
```

## API 路由

前端的 `/api/v1/...`、`/api/v2/...` 请求通过 Caddy `handle_path /api/*` 去掉 `/api` 前缀后转发至后端；后端原生 `/v1`、`/v2` 路由也可直接转发。

## GitHub 自动化测试

最新通过记录：<https://github.com/cnmay1032-tech/PPanel-Stable-Installer/actions/runs/46588162549>

CI 已通过以下检查：
- Debian 12 / 13 上安装脚本的 Bash 语法和 ShellCheck 兼容性
- amd64 / arm64 上 PostgreSQL、Redis、PPanel 后端启动及 readiness / healthz
- 官方管理端、用户端发布包下载和 SHA-256 校验
- Caddy 管理端、用户面板、API 的 HTTP 路由及静态前端交付
- PostgreSQL 备份文件 SHA-256 校验、数据库恢复，以及恢复后探针数据完整性

CI 使用 GitHub 托管测试环境；它没有替代真实 Debian 主机安装，也没有验证你域名的公网 DNS、ACME 证书签发、浏览器端管理员登录、完整用户业务流程或真实生产网络条件。

## 生产状态

**通过自动化集成测试的生产候选版，尚未完成生产验收。** 仍需真实 Debian 12/13 主机端到端安装、三个域名公网 DNS/HTTPS 验证、管理员及用户端完整业务流程、PostgreSQL/Redis/Caddy 镜像 digest 锁定、异机加密备份策略、升级/回滚演练和安全审计。

数据库迁移后不能简单回退容器镜像；升级前必须执行备份，并在预生产验证迁移和恢复。建议先在新服务器安装并完成域名、登录和关键业务验收，再导入真实用户数据。

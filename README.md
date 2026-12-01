# PPanel Stable Installer

Debian 12 / Debian 13 一键安装器，固定使用官方发布版本，不使用 latest / nightly 滚动标签。

## 固定版本

| 组件 | 固定版本 |
|---|---|
| PPanel Backend 官方二进制 | `v2.1.0` |
| 本机后端容器镜像 | `ppanel-server:2.1.0`（由官方二进制构建） |
| Admin Web | `perfect-panel/frontend v1.25.1` |
| User Web | `perfect-panel/frontend v1.25.1` |
| PostgreSQL | `16.16` |
| Redis | `7.4.12-bookworm` |
| Caddy | `2.11.9` |

截至本次验证，Docker Hub 尚无官方 `ppanel/ppanel-server:2.1.0` 标签。为避免回退到 2.0.0 或滚动标签，本安装器直接下载官方 backend v2.1.0 Linux amd64/arm64 Release 压缩包，校验 SHA-256 后在目标服务器构建本地容器镜像。运行的后端程序仍是官方 2.1.0 发布二进制。

## 域名

- 管理端：https://admin.258158.xyz
- API：https://api.258158.xyz
- 用户端：https://jokercloud.258158.xyz

三个域名 A/AAAA 记录必须指向新服务器；公网 TCP 80/443 必须开放。Caddy 自动申请 HTTPS 证书。

## 安装

仅用于全新 Debian 12/13 amd64/arm64 服务器。不会覆盖已有 `/opt/ppanel`，也不会自动导入旧服务器数据。

```bash
curl -fsSL https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main/install.sh | sudo bash
```

安装器要求输入 `INSTALL` 确认。数据库和 Redis 不发布公网端口；后端仅绑定本机回环地址。

首次管理员密码由后端首次启动时随机生成并只输出一次：
```bash
docker logs ppanel-server
```
首次登录后立即修改密码。

## CI 测试范围

GitHub Actions 针对后端 v2.1.0 + 前端 v1.25.1 执行：
- Bash 语法、ShellCheck、Debian 12/13 兼容性；
- amd64/arm64 下载官方后端 Release 二进制并校验 SHA-256，构建容器镜像，连接 PostgreSQL/Redis 并检查 `/readyz`、`/healthz`；
- 下载官方 1.25.1 管理端/用户端包并校验 SHA-256；
- Caddy 配置校验，管理端、用户端静态文件交付及 API 反向代理；
- PostgreSQL 备份、SHA-256、恢复和探针数据完整性。

CI 不等于真实公网生产验收：仍需在你的新服务器验证三个域名 DNS/ACME、浏览器实际登录、节点接入、订单/支付等完整业务流程。EPay 尚未进行真实商户支付闭环测试。上线前请在新服务器完成管理员登录、用户注册/登录、订阅、节点、订单和支付验收。

## 运维与恢复

```bash
cd /opt/ppanel
docker compose ps
docker compose logs -f ppanel
docker compose logs -f caddy
sudo /opt/ppanel/scripts/backup.sh
```

备份包含数据库、配置和前端文件，含客户数据及密钥，必须存放在加密的异机存储。恢复会替换当前数据库及部署配置，必须先在预生产环境演练。

## 升级与回滚

PPanel 2.1.0 会执行数据库迁移。数据库迁移后不能只回退镜像版本；升级前先备份，并在预生产环境演练迁移及恢复。本安装器只面向全新安装，不是旧版在线升级工具。

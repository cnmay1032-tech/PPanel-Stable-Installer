# PPanel Stable Installer

Debian 12 / Debian 13 中文完整面板安装器，适配官方新版独立前后端架构。

## 当前固定组件版本

- 后端：`ppanel/ppanel-server:1.21.7`。官方 backend README 明确说明 Docker 的 `lts` 标签固定指向 1.21.7；安装器使用明确版本标签，避免依赖可移动标签。
- 前端：官方 `perfect-panel/frontend` Release `v1.24.0`，使用管理端和用户端的 `with-api` 构建包。
- 数据库：PostgreSQL 16。
- 缓存：Redis 7。
- 反向代理和 HTTPS：Caddy 2。

前后端版本均为正式发布版本，但上游没有提供逐版本兼容矩阵。因此本仓库不能仅凭版本号宣称组合已获官方兼容认证；必须通过预生产环境的登录、管理、用户、订阅、支付、节点、邮件等实际业务验收。

## 安装

先将主域名的 A/AAAA 记录解析到服务器，并确保 80/443 端口可从公网访问。安装器会使用三个子域名：

- `admin.example.com`
- `user.example.com`
- `api.example.com`

然后执行：

```bash
curl -fsSL https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main/install.sh | sudo bash
```

安装器会校验 Debian 12/13、amd64/arm64、DNS 解析、端口占用、前端发布包 SHA-256，并在启动前执行 `docker compose config --quiet`。数据库和 Redis 不发布公网端口，后端只绑定到本机回环地址。

## API 路由说明

官方前端分离部署文档说明，新版前端使用后端的 `/v1`、`/v2` 路由；带 `/api` 前缀的构建包需要由反向代理去掉 `/api` 前缀。因此 Caddy 对 `/api/*` 使用 `handle_path` 转发，令 `/api/v1/...` 到达后端时成为 `/v1/...`，`/api/v2/...` 同理。管理端、用户端和 API 子域名均配置了此规则。

## 运维目录

默认安装目录：`/opt/ppanel`

```bash
cd /opt/ppanel
docker compose ps
docker compose logs -f ppanel
docker compose logs -f caddy
```

敏感文件 `.env` 和 `etc/ppanel.yaml` 不要公开。数据库和 Redis 数据位于 Docker named volumes。

## 生产状态声明

**当前仍为生产候选版，不是已验收的生产稳定版。** 尚未完成真实 Debian 12/13 amd64/arm64 的端到端测试、完整业务流程验收、PostgreSQL/Redis/Caddy 镜像摘要锁定、自动化备份与恢复演练、升级/回滚演练。尤其是后端数据库迁移后不能仅靠回退容器镜像完成安全回滚；必须先验证备份恢复流程。

在上述门槛通过之前，不要把它部署到承载真实用户、订单或支付数据的生产服务器。

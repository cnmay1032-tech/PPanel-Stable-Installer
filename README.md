# PPanel Stable Installer

Debian 12 / Debian 13 中文完整面板安装器，适配官方新版独立前后端架构。

## 功能

- 官方后端 Docker 镜像：生产模式固定 LTS，不允许滚动/预发布通道
- 官方前端 Release：分别下载管理端和用户端静态发布包
- PostgreSQL 16 + Redis 7，自动生成随机凭据
- Caddy 反向代理，自动申请和续期 HTTPS 证书
- 管理端、用户端、API 分别使用 admin./user./api. 子域名
- 后端 /readyz 就绪检查；数据库与 Redis 不对公网发布
- 支持 Debian 12/13，amd64/arm64

## 安装

先将主域名的 A/AAAA 记录解析到服务器，并确保 80/443 端口可从公网访问。需要配置三个子域名：
- admin.example.com
- user.example.com
- api.example.com

然后执行：
```bash
curl -fsSL https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main/install.sh | sudo bash
```

生产安装器固定使用后端 LTS 通道及前端官方正式版 v1.24.0，不开放 Beta、Nightly、Latest 或自定义版本选择。官方目前未发布可供我们据以声明兼容的前后端逐版本矩阵，因此即使两者均为正式版，也必须先通过预生产环境验收，才能认定为本项目支持的生产组合。

## 组件版本来源

- 后端镜像通道：官方 backend 项目说明 LTS 固定在 1.21.7；stable latest 使用 latest 标签。生产安装器不使用 Beta/Nightly/Latest。LTS 标签本身仍由上游维护，正式升级前需要先在预生产环境测试并备份数据库。
- 前端静态包：官方 frontend Releases 的 ppanel-admin-web.tar.gz 与 ppanel-user-web.tar.gz。下载后会检查压缩包及 index.html。
- 安装器使用官方带 /api 前缀的前端发布包，并由反向代理将 API 请求转发到后端。

## 目录与运维

默认安装目录：/opt/ppanel

```bash
cd /opt/ppanel
docker compose ps
docker compose logs -f ppanel
docker compose logs -f caddy
docker compose pull && docker compose up -d
```

敏感文件 .env 与 etc/ppanel.yaml 请勿公开。数据库和 Redis 数据位于 Docker named volumes。升级前必须备份数据库；官方说明数据库迁移执行后不支持直接降级，回滚需恢复备份。

## 重要

- 需要三个子域名 DNS 记录都正确指向本服务器。
- Caddy 自动 HTTPS 需要公网可访问 80/443；不要提前让其他服务占用这两个端口。
- 安装器会预检三个子域名的 DNS、80/443 端口占用及前端发布包完整性。
- 当前配置仍处于候选阶段：未完成真实 Debian 12/13 端到端测试、完整业务流程验收、镜像摘要锁定、备份恢复演练及升级/回滚演练。未经这些测试，不应部署到承载真实用户和订单的生产环境。

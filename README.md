# PPanel Stable Installer

Debian 12 / Debian 13 中文完整面板安装器，适配官方新版独立前后端架构。

## 功能

- 官方后端 Docker 镜像：LTS（默认）、Latest、Beta、Nightly、自定义标签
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

安装器会提示选择后端通道、前端版本和主域名。默认后端 LTS；默认前端版本 v1.24.0（可输入其他发布版本）。前后端官方没有在安装器仓库提供完整的逐版本兼容矩阵，因此版本组合仍需在测试环境验证；不要仅凭版本号推断兼容。

## 组件版本来源

- 后端镜像通道：官方 backend 项目说明 LTS 固定在 1.21.7；stable latest 使用 latest 标签。Beta/Nightly 是预发布通道，数据库迁移可能不兼容回滚。
- 前端静态包：官方 frontend Releases 的 ppanel-admin-web.tar.gz 与 ppanel-user-web.tar.gz。下载后会检查压缩包及 index.html。
- 前端构建默认 API base/prefix 为空，安装器在各自域名代理 /v1、/v2 到后端。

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
- 目前提供完整自动部署配置，但尚未在真实 Debian 12/13 机器上完成端到端实机验证。首次生产部署前建议先在测试机验证。

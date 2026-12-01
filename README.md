# PPanel Stable Installer

Debian 12 / Debian 13 中文安装器。默认选择官方后端 LTS 通道。

## 一键运行
```bash
curl -fsSL https://raw.githubusercontent.com/cnmay1032-tech/PPanel-Stable-Installer/main/install.sh | sudo bash
```

## 当前范围与重要限制
首个版本部署官方 PPanel 后端、PostgreSQL 16 和 Redis 7，随机生成数据库/Redis 密码，保存于权限为 600 的 .env，并启用健康检查和持久化数据卷。

**这不是完整前后端 Web 面板安装。** 官方当前采用独立前后端架构；管理端和用户端需要分别构建/部署，并通过 /v1、/v2 路由访问后端。尚未确认有与后端 LTS 同步兼容的前端容器标签，因此不会错误拼接旧的 ppanel-admin-web:latest / ppanel-user-web:latest 镜像。

## 版本选项
- LTS：官方后端 LTS 通道（官方后端仓库说明当前固定于 1.21.7）。
- Latest：官方后端功能线。
- 自定义：输入官方后端镜像标签。

## 管理命令
在 /opt/ppanel 执行：`docker compose ps`、`docker compose logs -f ppanel`、`docker compose pull && docker compose up -d`。

配置文件：etc/ppanel.yaml；敏感连接信息：.env。请勿公开 .env。生产环境请配置 HTTPS、防火墙并定期备份。

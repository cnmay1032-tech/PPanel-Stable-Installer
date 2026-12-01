# PPanel Stable Installer

Debian 12 / Debian 13 一键安装器，固定使用官方发布版本，不使用 latest / nightly 滚动标签。

## 固定版本

| 组件 | 固定版本 |
|---|---|
| PPanel Backend 官方源码基线 | `v2.1.0` |
| 本机后端容器镜像 | `ppanel-server:2.1.0-email-audit.1`（官方源码应用邮件日志补丁后构建） |
| Admin Web | `perfect-panel/frontend v1.25.1` |
| User Web | `perfect-panel/frontend v1.25.1` |
| PostgreSQL | `16.16` |
| Redis | `7.4.12-bookworm` |
| Caddy | `2.11.9` |

本安装器以官方 backend `v2.1.0` 固定源码为基线，在构建阶段应用仓库内的邮件日志补丁，并从源码编译本机镜像。补丁只改变邮件审计记录：显示收件人、主题和已渲染正文；验证码、密码、令牌、密钥等模板字段值在写入日志前替换为 `[REDACTED]`。镜像不使用 latest/nightly，也不依赖未发布的 Docker Hub 标签。

## 域名

- 管理端：https://admin.258158.xyz
- API：https://api.258158.xyz
- 用户端：https://jokercloud.258158.xyz

三个域名 A/AAAA 记录必须指向新服务器；公网 TCP 80/443 必须开放。Caddy 自动申请 HTTPS 证书。安装器会在首次启动配置中明确允许管理端和用户端两个浏览器来源。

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

## EPay 正式支付配置（安装后必须完成）

后端首次启动后，先登录管理端，在 **系统设置 → 站点设置** 将站点地址设为：

`https://api.258158.xyz`

然后在 **支付方式** 新建或检查 EPay 收款方式，字段按以下规则填写：

| 字段 | 设置 |
|---|---|
| Platform | `EPay`（必须是这个平台标识） |
| Enable | 开启 |
| 商户 ID（pid） | 你的真实商户 ID |
| 网关 URL | `https://pai.yunpay.site/` |
| Version | `v1` |
| Checkout mode | `page` |
| Type | 留空（页面收银台模式） |
| Key | 填写商户后台当前有效的 V1 商户密钥 |
| Domain | `https://api.258158.xyz` |

保存后确认支付方式在用户端可见。后端通知地址应为：

`https://api.258158.xyz/v1/notify/EPay/{支付方式通知令牌}`

其中通知令牌由 PPanel 自动生成，不要自行编造。不要把商户密钥放进前端或公开仓库。若曾经把密钥发到聊天、截图或公开位置，应先在商户后台轮换密钥，再更新 PPanel 配置。

**重要：** `/v1/public/payment/methods` 是登录用户接口，需要用户端已登录并携带有效用户令牌；未登录时出现 `User token is empty` 不能证明 EPay 网关或密钥错误。若仍提示找不到支付方式，优先确认支付方式的 Platform 精确为 `EPay`、Enable 已开启，并确认前端已成功登录。

## 邮件消息记录修复

新版本的 **修复后发送的邮件** 会显示真实收件人、主题、邮件类型和已渲染正文。验证码、密码、令牌、密钥等模板变量值会在保存日志前脱敏；SMS 记录仍保持收件人和内容脱敏。正文最多保存 64 KiB，主题最多 998 字节。旧记录已由此前的安全迁移覆盖，无法恢复原始内容；此补丁不会尝试从备份或日志猜测恢复。

## CI 测试范围

GitHub Actions 针对后端 v2.1.0（应用邮件日志补丁后构建）+ 前端 v1.25.1 执行：
- Bash 语法、ShellCheck、Debian 12/13 兼容性；
- amd64/arm64 从固定官方 v2.1.0 源码应用补丁，运行邮件日志单元测试并构建容器镜像；启动后端并连接 PostgreSQL/Redis，检查 `/readyz`、`/healthz`；
- 下载官方 1.25.1 管理端/用户端包并校验 SHA-256；
- Caddy 配置校验，管理端、用户端静态文件交付及 API 反向代理；
- PostgreSQL 备份、SHA-256、恢复和探针数据完整性。

CI 不等于真实公网生产验收：仍需在你的新服务器验证三个域名 DNS/ACME、浏览器实际登录、节点接入、订单/支付等完整业务流程。EPay 尚未进行真实商户支付闭环测试；以上是后端 v2.1.0 的配置要求，不代表已验证真实商户收款。上线前请在新服务器完成管理员登录、用户注册/登录、订阅、节点、订单和支付验收。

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

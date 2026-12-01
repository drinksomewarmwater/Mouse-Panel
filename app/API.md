# Mouse Panel API（App 用的接口）

App 直接调面板现成的 REST API。面板地址由用户在登录页输入，
所有路径都拼在该地址后面（例如 `https://panel.example.com:8443/api/me`）。
认证是 `panel_session` cookie（`HttpOnly; Secure; SameSite=Lax`，
30 天），由 `POST /api/login` 的 `Set-Cookie` 发下来，之后每次请求都带上。

约定：成功返回 JSON；失败返回 `{"error": "..."}`，HTTP 状态码 400 / 401 / 403 / 404 / 500。
`{username}`、`{id}` 出现时须 URL 编码。

## 无需登录

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| GET | `/api/setup-state` | 是否还需要首次设置（只返回 `{"needs_setup": bool}`） |
| GET | `/api/config` | 面板名称 `{"panel_name": "..."}`（公开） |
| GET | `/sub/<32 位十六进制 token>` | 该用户的订阅（按 User-Agent 返回 Clash YAML / sing-box JSON / 纯文本；带 `Subscription-Userinfo` 头） |

## 登录与会话

| 方法 | 路径 | 请求体 | 返回 |
| ---- | ---- | ------ | ---- |
| POST | `/api/login` | `{"username", "password"}` | `{"ok": true, "username", "role"}` + `Set-Cookie: panel_session=...`。账号未设密码时 401 + `{"needs_setup": true}` |
| POST | `/api/logout` | — | `{"ok": true}`（并清 cookie） |
| GET | `/api/me` | — | `{"username", "role", "enabled", "disabled_reason", "allow_pw_change", "allow_name_change"}` |

## 首次设置

| 方法 | 路径 | 请求体 | 说明 |
| ---- | ---- | ------ | ---- |
| POST | `/api/setup` | `{"username", "token", "password"}` | 新用户用管理员给的一次性口令设自己的密码（≥6 位） |
| POST | `/api/admin/setup` | `{"username", "password"}` | 建第一个管理员；已有管理员后永久失效 |

## 仪表盘（管理员）

| 方法 | 路径 | 返回 |
| ---- | ---- | ---- |
| GET | `/api/data` | 本机流量与服务：`{updated, domain, panel_domain, quota_gb, traffic: {month, rx, tx, today: {date, rx, tx}}, certs: {node: {domain, not_after, days_left}, panel: {...}}, services: {"sing-box", "hysteria-server"}, alert_threshold_pct, disable_threshold_pct}` |
| GET | `/api/links` | 本机管理员节点链接 `{"vless", "hy2"}` |
| GET | `/api/servers` | `{"servers": [{id, name, type: "local"\|"remote", host, port, quota_gb, hop}]}` |
| GET | `/api/remote/{id}/status` | 远程服务器状态：`{domain, singbox, hysteria, traffic, today, month, cert, quota_gb, alert_threshold_pct, disable_threshold_pct}` |
| GET | `/api/remote/{id}/links` | `{"vless", "hy2"}` |
| GET | `/api/d1/status`、`/api/d1/links` | 第一台远程服务器的同款接口（兼容别名） |
| GET | `/api/alerts` | Telegram 预警设置与各服务器状态 |

## 轮换凭证（管理员）

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| POST | `/api/rotate?node=vless\|hy2` | 轮换本机管理员链接，返回 `{"ok", "node", "link", "users_rotated"}` |
| POST | `/api/remote/{id}/rotate?node=vless\|hy2` | 轮换指定远程服务器 |
| POST | `/api/d1/rotate?node=vless\|hy2` | 第一台远程服务器 |

## 用户管理（管理员）

| 方法 | 路径 | 请求体 / 返回 |
| ---- | ---- | ------------- |
| GET | `/api/admin/users` | `{"users": [...]}`，每项含用量（见下） |
| POST | `/api/admin/users` | `{"username", "limits": {serverId: GB\|null}, "expires_at": Unix秒\|null}` → `{"ok", "username", "setup_token"}`（一次性口令） |
| DELETE | `/api/admin/users/{username}` | 删用户（含用量记录）；管理员不能删 |
| GET | `/api/admin/users/{username}/sub` | `{"sub_url": "..."}` |
| GET | `/api/admin/users/{username}/rotate` | 轮换该用户 HY2 密码 + VLESS UUID + 订阅 token（登录密码不变） |
| POST | `/api/admin/users/{username}/password` | `{"password"}`（≥6 位，同时改 HY2 密码）；只传 `{"password": "", "allow_pw_change": bool}` 时只改自改密码开关 |
| POST | `/api/admin/users/{username}/limit` | `{"limits": {serverId: GB\|null}}` 或旧式 `{"limit_gb": GB}` |
| POST | `/api/admin/users/{username}/expiry` | `{"expires_at": Unix秒\|null}`（null = 永久） |
| POST | `/api/admin/users/{username}/enable` | `{"enabled": bool}` → `{"ok", "expiry_cleared": bool}` |
| POST | `/api/admin/users/{username}/rename` | `{"new_username"}`；只传 `{"new_username": "", "allow_name_change": bool}` 时只改自改名开关 |
| POST | `/api/admin/password` | `{"password"}`（≥6 位，只改管理员面板密码） |

用户对象字段：`id, username, role, limit_gb, limits_json, limits: {serverId: GB|null}, disabled_json, disabled: {serverId: bool}, enabled, disabled_reason, created_at, hy2_password, pw_set, vless_uuid, vless_port, allow_pw_change, allow_name_change, expires_at`，以及用量字段 `month, month_tx, month_rx, month_total, today, today_tx, today_rx, today_total, servers: {id: {month_tx, month_rx, month_total, today_tx, today_rx, today_total}}`。

## 普通用户自助

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| GET | `/api/user/links` | `{"d2", "d1", "vless_d2", "vless_d1", "servers": [{id, name, link, vless_link, disabled}], "disabled", "server_names"}`（d2=本机，d1=第一台远程） |
| GET | `/api/user/usage` | 自己的用量，字段同上；另有 `limit_gb, limits, disabled, enabled, disabled_reason, panel_name, updated, server_names` |
| GET | `/api/user/sub` | `{"sub_url": "..."}`（只返回自己的） |
| POST | `/api/user/password` | `{"current_password", "new_password"}`（≥6 位；同时改 HY2 密码） |
| POST | `/api/user/rename` | `{"new_username"}` |

## 服务器管理（管理员）

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| POST | `/api/servers` | `{"name", "host", "port", "quota_gb"?}` → `{"ok", "id", "warning"?}`（会先 SSH 探通，不通也保存、只给警告） |
| PUT | `/api/servers/{id}` | `{"name", "host"?, "quota_gb"? (null 清除), "hop"?}` |
| DELETE | `/api/servers/{id}` | 删远程服务器；本机不能删 |

## 面板与预警设置（管理员）

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| POST | `/api/config` | `{"panel_name"}`（1–32 字符） |
| POST | `/api/alerts` | `{"alert_threshold_pct", "disable_threshold_pct", "telegram_chat_id"?, "telegram_bot_token"?}`（提醒阈值须小于停用阈值） |
| POST | `/api/alerts/test` | 发一条测试 Telegram 消息 |
| DELETE | `/api/alerts` | 清空 Telegram 设置 |
| GET | `/api/admin/logs?all=1` | 导出运行日志（纯文本下载） |

## 音乐（各用户自己的歌单）

| 方法 | 路径 | 说明 |
| ---- | ---- | ---- |
| GET | `/api/music` | `{"tracks": [{id, name, artist, file}]}` |
| POST | `/api/music/upload` | multipart `file`（mp3/flac/ogg/wav/m4a，≤100MB） |
| POST | `/api/music/delete` | `{"ids": [...]}` |
| POST | `/api/music/order` | `{"ids": [...]}`（新顺序） |

App V1.2.0 暂未接入音乐上传/播放与预警设置；接口已列在这里，供后续版本使用。

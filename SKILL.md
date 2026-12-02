---
name: tailscale-derp
description: 部署或排查自建 Tailscale DERP 中继，包括 SSH 安装、自定义 DERP TCP 和 STUN UDP 端口、证书指纹、tailnet 策略和客户端准入验证。
---

# 部署 Tailscale DERP

阅读 [README.md](README.md) 了解版本、证书、隐私和验证要求。

1. 要求用户提供 SSH 登录方式（目标、端口或 SSH 配置别名，以及如何取得 root 权限）、DERP TCP 端口和 STUN UDP 端口。已有明确值就直接使用。优先用本机已配置的 SSH 别名。凭据由本机 SSH 客户端管理，勿要求用户粘贴密码、私钥或认证密钥。提醒用户在云安全组入站放行这两个对应协议的端口。检查主机防火墙和现有监听，避免改动无关规则。
2. 确认公网 IPv4、远端 Linux/systemd 及 Go 工具链。根据 [Tailscale 官方构建说明](https://github.com/tailscale/tailscale/tree/main/cmd/derper) 选择明确的稳定版本并为二进制使用同一源码版本。非默认 SSH 端口、密钥或跳板可通过 SSH 别名传入。脚本要求能通过 SSH 非交互以 root 执行。若用户使用 sudo，按授权调整 SSH 执行方式。对已有服务，先检查实际单元及端口并备份，再按需修改，保留证书、节点密钥和 tailscaled 状态。
3. 全新部署运行 `scripts/deploy.sh prepare SSH_TARGET TCP_PORT UDP_PORT PUBLIC_IPV4 VERSION`。脚本安装同版本组件，启动 userspace 模式的 tailscaled 并生成尚未启动的 derper 单元，默认启用 `-verify-clients`。由用户在自己的终端运行脚本提示的登录命令，并在浏览器授权加入正确的 tailnet，按需批准设备。授权链接留在用户终端。确认需要走中继的设备对服务器的 tailscaled 可见。
4. 登录完成后用相同参数运行 `scripts/deploy.sh enable …`，启动并设为开机自启，输出带证书指纹的 derpMap。需要重新导出时运行 `scripts/deploy.sh check …`。示例区域 901 如有冲突，改区域键和两处 RegionID，同时确保节点名及区域代码唯一。将区域合并到现有 [Access Controls JSON 策略](https://login.tailscale.com/admin/acls/file)，保留原有策略及官方中继配置。若没有控制台权限，交付配置供管理员合并。
5. 用 `python3 scripts/probe.py PUBLIC_IPV4 TCP_PORT UDP_PORT SHA256_HEX` 从公网检查证书指纹、DERP HTTP 升级及 Tailscale STUN 响应。本机通过而公网 UDP 超时则核对云安全组及系统防火墙。HTTP 101 只验证协议升级。另用 tailnet 设备的 `tailscale netcheck` 和 `tailscale ping <peer>` 或服务器连接指标验证已授权客户端。若未用独立未授权客户端测试拒绝，说明验证边界。核对服务运行、开机自启和实际启动参数。部署或验证失败时检查 journal 和 socket 访问权限，修复后再试。

读取 ACL、日志和诊断结果时，仅采集完成当前操作所需的字段，并先从输出中去除授权链接、凭据和无关设备信息。

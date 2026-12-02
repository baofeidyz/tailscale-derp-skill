# Tailscale DERP Skill

用于部署和排查自建 Tailscale DERP 中继的 Codex 技能。支持公网 IPv4、自定义 DERP TCP 和 STUN UDP 端口，以及基于本机 tailscaled 的客户端准入。

## 安装

将本仓库克隆或复制到 Codex 的个人技能目录，目录名使用 `tailscale-derp`。在 Codex 中调用 `$tailscale-derp`，提供 SSH 别名、端口和公网 IPv4。也可直接运行下方脚本。

## 部署

本机需要 Bash、SSH 和 Python 3。远端需要 Linux、systemd、Go、Python 3、OpenSSL 和 iproute2 的 `ss`。先核验 SSH 主机密钥，并配置可非交互以 root 执行的 SSH 连接。云安全组及系统防火墙需放行选定的 TCP 和 UDP 端口。

选择明确的稳定版标签，并核对该标签的 DERP 构建说明和 Go 要求。三个组件使用同一版本。此流程依赖该版本的 DERP 支持以 IP 作为手动证书的主机名、在首次启动时生成自签名证书，以及客户端支持 `sha256-raw:` 证书固定。版本行为以对应标签的上游源码为准。

下列变量由部署者按环境设置。

```bash
./scripts/deploy.sh prepare "$SSH_TARGET" "$TCP_PORT" "$UDP_PORT" "$PUBLIC_IPV4" "$TAILSCALE_VERSION"
# 在自己的终端登录服务器，执行 prepare 提示的 tailscale up 并完成浏览器授权
./scripts/deploy.sh enable "$SSH_TARGET" "$TCP_PORT" "$UDP_PORT" "$PUBLIC_IPV4" "$TAILSCALE_VERSION"
python3 scripts/probe.py "$PUBLIC_IPV4" "$TCP_PORT" "$UDP_PORT" "$SHA256_HEX"
```

- `prepare` 安装二进制到 `/usr/local/libexec/tailscale-derp`，写入两个 systemd 单元，并启用 `tailscaled`。检测到已有同名服务时退出。已有服务应先检查及备份，再按现状调整。
- `enable` 要求节点已经登录，启动 `derper` 并输出 `derpMap`。证书与密钥留在 `/var/lib/derper/certs`，节点状态留在 `/var/lib/tailscale`。证书更新后，用 `check` 重新导出指纹，再同步 tailnet 策略。
- 将导出的区域合并进 tailnet 现有策略，保留其他区域和规则。如果 901 已被占用，一并修改区域键、两处 `RegionID` 和节点名，并确保区域代码唯一。所需客户端必须对中继主机上的 `tailscaled` 可见。
- 公网探测覆盖证书指纹、HTTP 升级和 STUN。另从授权客户端验证日志或指标能证实流量经过该中继，并从独立的未授权客户端验证准入拒绝。HTTP 101 本身无法证明准入结果。当前仓库仅完成本地检查，尚无实机验收记录。

## 排查

- SSH 登录失败时，先用 `ssh -o BatchMode=yes "$SSH_TARGET" id -u` 确认远端输出为 `0`。
- 服务启动失败时，在服务器查看 `systemctl status tailscaled derper` 和 `journalctl -u tailscaled -u derper -b`。检查登录状态、端口占用、证书目录及 DERP 服务能否访问 tailscaled socket。
- 使用原部署参数运行 `./scripts/deploy.sh check "$SSH_TARGET" "$TCP_PORT" "$UDP_PORT" "$PUBLIC_IPV4" "$TAILSCALE_VERSION"`，确认两个服务正在运行并重新导出映射。从导出的 `CertName` 复制 `sha256-raw:` 后的 64 位十六进制值作为 `SHA256_HEX`。
- STUN 从公网超时时，检查安全组和主机防火墙的 UDP 入站规则。证书指纹不符时，核实探测地址、端口和当前证书，再更新策略。

## 数据与隐私

SSH 凭据使用本地配置。设备授权链接在自己的终端和浏览器中处理。共享排障结果前移除凭据、完整授权链接和无关设备信息。导出的映射含公网 IP、端口和证书指纹。

构建过程使用远端 Go 模块下载配置。设备注册需要连接 Tailscale 控制面。默认的连接诊断日志会发往 Tailscale。若部署要求禁用上传，在远端为 `tailscaled.service` 添加 systemd drop-in，配置 `[Service]` 下的 `Environment=TS_NO_LOGS_NO_SUPPORT=true`，然后重载 systemd 并重启 `tailscaled`。关闭日志会影响诊断支持。

- [DERP 构建与部署](https://github.com/tailscale/tailscale/tree/main/cmd/derper)
- [证书实现](https://github.com/tailscale/tailscale/blob/main/cmd/derper/cert.go)
- [Tailscale 日志设置](https://tailscale.com/docs/reference/tailscaled)

## 许可证

[MIT](LICENSE)

# 纯后量子 HTTPS 实验部署（TEST ONLY）

本实验记录 2026-12-14 在 Debian 虚拟机、Windows 11 宿主机及 Chrome 上完成的纯后量子 HTTPS 部署流程。操作者报告启用 Chrome 企业策略后完成访问实验。浏览器版本号、最终证书信任状态与浏览器握手抓包未单独记录；下文提供可复现的验证方法。

本目录只提供交互式 CA 签发脚本及独立 NGINX 配置，不自动安装软件、不修改系统配置、不启动服务、不导入根证书。不要将实验 CA 用于生产或提交生成的私钥。

## 1. 密码学架构

| 项目 | 配置 |
| --- | --- |
| 根 CA | ML-DSA-87，自签名，名称 AltasCI PQC TEST Root CA |
| 根 CA 有效期 | 签发起 7 天 |
| HTTPS 证书 | ML-DSA-65，根 CA 直接签发，包含域名 SAN 和 serverAuth |
| HTTPS 证书有效期 | 签发起 1 天 |
| 密钥交换 | 仅 MLKEM1024（纯 ML-KEM-1024） |
| TLS 握手签名 | mldsa65:mldsa87；当前叶证书实际使用 ML-DSA-65 |
| 协议及密码套件 | TLS 1.3 / TLS_AES_256_GCM_SHA384 |
| 会话恢复、早期数据 | 禁用 |

这里的“纯后量子”指非对称密钥交换与身份认证均使用 PQC；对称加密仍采用 AES-256-GCM。根 CA 的 pathlen:0 限制其下不能再签发中间 CA。本实验是服务端身份认证，不是 mTLS，也不是对整个系统的 CNSA 2.0 合规认证。

## 2. 检查环境

Debian 及类似 Linux 系统需要 Bash、GNU coreutils、grep、OpenSSL 3.5+（实际须支持相关算法）和带 HTTP SSL 模块、实际链接兼容 TLS 库的 NGINX。

~~~bash
openssl version
openssl list -signature-algorithms
openssl list -tls1_3 -tls-groups
openssl list -tls-signature-algorithms
nginx -V 2>&1
ldd "$(command -v nginx)" | grep -E 'libssl|libcrypto'
~~~

确认 ML-DSA-65、ML-DSA-87、MLKEM1024 和 mldsa65/mldsa87 可用。独立安装的 OpenSSL CLI 不会自动升级 NGINX 的 TLS 库；静态链接时 ldd 可能没有 libssl 输出，应检查构建信息及 nginx -t。若自编译库需要额外环境变量，按实际安装方式配置，尤其注意 systemd 服务所使用的库。

## 3. 创建 TEST CA 并签发 HTTPS 证书

从仓库根目录进入：

~~~bash
cd toolkit/pure-pqc-https
mkdir -p /root/pqc
bash pqc-ca-test.sh
~~~

如使用独立安装版本：

~~~bash
OPENSSL_BIN=/opt/pqc/openssl/bin/openssl bash pqc-ca-test.sh
~~~

以上示例在 root shell 执行。按交互提示填写：

~~~
CA directory [/root/pqc-ca]: /root/pqc/pqc-ca
HTTPS DNS name (e.g. pqc-test.altasci.com): pqc-test.internal.altasci.com
~~~

CA 目标目录不能已存在，父目录须存在。脚本先检查签名算法，再创建 CA、签发证书并验证用途及主机名。仅接受 ASCII DNS 名称（不含 URL、端口、通配符、IP）。脚本不提供复用现有 CA、续签或吊销管理；失败时保留已创建的文件以便检查。

生成内容：

| 文件 | 用途 |
| --- | --- |
| ca.key.pem | ML-DSA-87 根 CA 私钥 |
| ca.crt.pem | TEST 根 CA 公钥证书 |
| server.key.pem | ML-DSA-65 HTTPS 私钥 |
| server.crt.pem | HTTPS 叶证书 |
| server.csr.pem | 签发请求 |
| server.ext | X.509 扩展配置 |

目录权限 700，私钥 600，私钥不加密。CA 私钥不提供给客户端或 NGINX。检查有效期和链：

~~~bash
cd /root/pqc/pqc-ca
openssl x509 -in ca.crt.pem -noout -subject -issuer -dates
openssl x509 -in server.crt.pem -noout -subject -issuer -dates -ext subjectAltName
openssl verify -no-CApath -no-CAstore -CAfile ca.crt.pem \
    -purpose sslserver -verify_hostname pqc-test.internal.altasci.com server.crt.pem
~~~

预期 server.crt.pem: OK。

## 4. 配置 NGINX

本目录的 nginx.conf 是操作者实际使用的完整 Debian 系统 NGINX 配置，不是 conf.d 片段。它监听所有 IPv4 地址的 TCP 443，使用 /root/pqc/pqc-ca 下的叶证书和私钥，仅允许 MLKEM1024。若改变域名或 CA 目录，手动修改 server_name、ssl_certificate、ssl_certificate_key。

仅在独立实验虚拟机上替换系统配置，不要直接覆盖生产配置（会替换其他站点）。以 root 执行，从本目录开始：

~~~bash
backup="/etc/nginx/nginx.conf.before-pqc.$(date +%Y%m%d-%H%M%S)"
cp -a /etc/nginx/nginx.conf "$backup"
echo "Backup: $backup"
install -m 644 nginx.conf /etc/nginx/nginx.conf
nginx -t
~~~

配置检查通过后，启动未运行的实例或重载已运行实例：

~~~bash
if systemctl is-active --quiet nginx; then
    systemctl reload nginx
else
    systemctl start nginx
fi
systemctl status nginx --no-pager
ss -lntp | grep ':443'
~~~

若检查或启动失败，先查看 journalctl -u nginx -n 50 --no-pager 和 /var/log/nginx/error.log，必要时从备份恢复并执行 nginx -t 后重载。标准 root master 会加载证书私钥，www-data worker 不需要访问 CA 私钥；若采用非 root master 或服务沙箱禁止访问 /root，则应将服务器证书和服务器私钥放到受控的专用 TLS 目录，而不是放宽 /root 或 CA 私钥权限。

## 5. 从虚拟机本机验证纯 PQC HTTPS

不依赖 DNS、浏览器或 VMware 网络，指定 SNI、信任根和主机名：

~~~bash
printf 'GET / HTTP/1.1\r\nHost: pqc-test.internal.altasci.com\r\nConnection: close\r\n\r\n' | \
openssl s_client \
    -connect 127.0.0.1:443 \
    -servername pqc-test.internal.altasci.com \
    -verify_hostname pqc-test.internal.altasci.com \
    -CAfile /root/pqc/pqc-ca/ca.crt.pem \
    -verify_return_error \
    -tls1_3 \
    -groups MLKEM1024 \
    -sigalgs mldsa65:mldsa87 \
    -brief -ign_eof
~~~

如 CLI 不在 PATH，使用实际 OpenSSL 绝对路径。预期关键输出（格式因版本而异）：

~~~
Protocol version: TLSv1.3
Ciphersuite: TLS_AES_256_GCM_SHA384
Signature type: mldsa65
Verification: OK
Negotiated TLS1.3 group: MLKEM1024
HTTP/1.1 200 OK
AltasCI PURE PQC TEST ONLY
~~~

对照测试：使用相同的 SNI、CA 和签名参数，分别把 -groups MLKEM1024 换成 X25519、X25519MLKEM768，应无法完成 TLS 握手。保持纯 MLKEM1024，改为 -sigalgs ecdsa_secp256r1_sha256，也应无法握手。测试单项变量时其他参数不变。

## 6. VMware NAT、DNS 和 Windows 连接

实验网络示例：

- Windows VMnet8: 192.168.126.1/24
- Debian ens33: 192.168.126.131/24
- NGINX: TCP 443

两者处于同一 VMnet8 网段时，宿主机通常可直接访问来宾机，无需 NAT 转发或桥接。实际 IP 以 ip addr 和 ipconfig /all 为准，DHCP 地址可能变化。

Windows PowerShell：

~~~powershell
Test-NetConnection 192.168.126.131 -Port 443
~~~

若 TcpTestSucceeded 为 False，检查 nginx -t、ss -lntp、防火墙（nft list ruleset）、VMnet8 和代理。可在 Debian 执行 tcpdump -ni ens33 'tcp port 443' 定位连接是否抵达。

用内部 DNS 配置 A 记录，或者以管理员身份编辑 Windows 的 C:\Windows\System32\drivers\etc\hosts，添加：

~~~
192.168.126.131 pqc-test.internal.altasci.com
~~~

~~~powershell
ipconfig /flushdns
Test-NetConnection pqc-test.internal.altasci.com -Port 443
~~~

有系统代理、Clash/TUN 时确保域名和 VMnet8 网段直连，不经过会终止 TLS 的代理。不要使用 IP 地址访问替代域名验证，因为证书 SAN 是 DNS 名称。

## 7. Chrome 纯 ML-KEM 支持及企业策略

### 7.1 观察到的故障

直接访问 https://pqc-test.internal.altasci.com 时，Chrome 报告 ERR_SSL_VERSION_OR_CIPHER_MISMATCH（不受支持的协议）。服务器保持 ML-DSA 证书和 TLS 1.3，仅暂时更改：

~~~nginx
ssl_conf_command Groups X25519MLKEM768:MLKEM768:MLKEM1024;
~~~

执行 nginx -t && systemctl reload nginx 后，Chrome 可以获得 NGINX HTTP 响应，但出现 CA 不受信任的警告。这说明加入混合密钥交换后握手与应用层通信可进行，尚不能证明证书信任验证通过；该配置也不再严格限制纯密钥交换。

### 7.2 启用 ML-KEM-1024 偏好

在 chrome://version 查看版本。Chrome 146 起提供 PreferSlowKexAlgorithms 企业策略；cnsa2 模式可使兼容版本提供 ML-KEM-1024。策略调整算法偏好，不保证每个网站都会协商纯算法，也不是完整合规开关。ML-DSA 证书及签名能力是独立要求，仍需使用兼容版本。

以管理员权限运行 PowerShell，先查看是否已有策略，若有请记下原值、类型及来源，不要擅自覆盖组织管理策略：

~~~powershell
reg query "HKLM\SOFTWARE\Policies\Google\Chrome" /v PreferSlowKexAlgorithms
reg add "HKLM\SOFTWARE\Policies\Google\Chrome" /v PreferSlowKexAlgorithms /t REG_SZ /d cnsa2 /f
~~~

打开 chrome://policy，点击重新加载策略，确认 PreferSlowKexAlgorithms 的值为 cnsa2、状态正常。完全退出并重新启动 Chrome（包括后台进程），使旧连接不再复用。若策略未知，检查浏览器版本、策略名称、注册表值类型、现有组织策略及策略来源。

将 NGINX 恢复到本目录的严格配置：

~~~nginx
ssl_conf_command Groups MLKEM1024;
~~~

~~~bash
nginx -t && systemctl reload nginx
~~~

重新访问实验域名。本次实验操作者报告按该流程完成访问。该策略对 Chrome 整体生效，不仅限于实验站点。

### 7.3 TEST 根 CA 信任

若出现 ERR_CERT_AUTHORITY_INVALID，先确认域名、证书时间、签发链，并通过可信途径获取根 CA 公钥证书。可在服务器计算证书 SHA-256 指纹：

~~~bash
openssl x509 -in /root/pqc/pqc-ca/ca.crt.pem -noout -fingerprint -sha256
~~~

仅把 ca.crt.pem 复制至专用测试客户端，核对指纹；绝不要复制 ca.key.pem 或 server.key.pem。若需要验证浏览器完整信任链，可在专用测试 Windows 用户/虚拟机的 certmgr.msc 中进入 Trusted Root Certification Authorities / Certificates，导入已核对的 TEST 根证书，再重启浏览器。具体 ML-DSA 根证书导入与信任能力依赖平台、Chrome 版本及策略；若系统拒绝导入，不要关闭浏览器证书验证或降低全局安全设置。使用显式 -CAfile 的 OpenSSL 验证作为独立基准。

访问成功且无证书警告才说明浏览器在该环境中通过信任验证。即使只存在信任警告，也可用握手信息区分密码学协商与证书信任两个阶段。

### 7.4 确认 Chrome 实际协商的算法

可通过 DevTools Security 面板查看连接信息；部分版本不显示组名。更可靠的是使用 Wireshark 在 Windows VMnet8 网卡抓包，过滤：

~~~
ip.addr == 192.168.126.131 && tls
~~~

在 Client Hello 的 supported_groups、signature_algorithms、key_share 查看客户端能力，在最终 Server Hello 的 key_share 查看服务器实际选择（不要把 HelloRetryRequest 的请求或客户端提供的列表当成最终协商结果）。

| TLS Supported Group | ID |
| --- | --- |
| MLKEM768 | 0x0201 |
| MLKEM1024 | 0x0202 |
| X25519MLKEM768 | 0x11EC |

应观察最终 Server Hello 选择 MLKEM1024。TLS 1.3 CertificateVerify 消息加密，普通抓包不能直接确认其签名算法；结合严格的 NGINX 配置、证书和 OpenSSL 实测验证。需要记录成功请求时，可在 NGINX http 块替换 access_log off，并按版本支持情况加入：

~~~nginx
log_format pqc '$remote_addr $host protocol=$ssl_protocol cipher=$ssl_cipher group=$ssl_curve';
access_log /var/log/nginx/pqc-access.log pqc;
~~~

nginx -t 后重载。若 $ssl_curve 未知或为空，移除该变量，使用 Wireshark 验证。访问日志只能记录成功到达 HTTP 层的请求。

## 8. 常见问题

| 现象 | 排查及处理 |
| --- | --- |
| nginx -t 提示 SSL_CONF_cmd Groups 或 SignatureAlgorithms 失败 | 实际链接的 TLS 库不支持算法；检查 nginx -V、动态库和 provider |
| nginx 无法加载私钥 | 核对路径、证书匹配、root master 和目录访问限制，不要扩大 CA 私钥权限 |
| Windows TCP 443 不通 | 检查 VMnet8、监听、防火墙和代理 |
| 域名解析到错误 IP | 修正 DNS/hosts，并刷新缓存 |
| ERR_SSL_VERSION_OR_CIPHER_MISMATCH | 先确认 OpenSSL 纯 PQ 握手；核对 Chrome 提供的组和签名，启用 cnsa2 策略 |
| 添加 X25519MLKEM768 后可以访问 | 混合组兼容性得到验证，不能据此声称纯 PQC |
| ERR_CERT_AUTHORITY_INVALID | 核对 TEST 根 CA 信任与平台支持；不同于密钥交换失败 |
| ERR_CERT_DATE_INVALID | 检查系统时钟及证书有效期；叶证书仅 1 天 |
| ERR_CERT_COMMON_NAME_INVALID | SAN 必须匹配实际访问的域名 |
| HTTPS PQC 探测工具默认握手失败 | 默认 OpenSSL 组可能不含纯 ML-KEM；查看强制 MLKEM1024 与 ML-DSA 组合探测的结果 |

可使用上一级的探测工具（需配置实验域名解析）：

~~~bash
bash ../https-pqc-probe.sh --ca-file /root/pqc/pqc-ca/ca.crt.pem \
    https://pqc-test.internal.altasci.com
~~~

重点查看 TLS-1.3 group MLKEM1024 + ML-DSA 是否 CONFIRMED、证书验证是否 0 (ok)。单独限定 mldsa65 可能因根 CA 使用 mldsa87 而限制证书签名选择，不能简单将失败判为不支持；显式组合 mldsa65:mldsa87 验证更可靠。

## 9. 实验结束及回滚

- 将 NGINX 恢复到之前记录的备份配置，检查 nginx -t 后重载；独立实验虚拟机如不再需要服务可停止 nginx。
- 若原来不存在 Chrome 策略，删除本次新增值：在管理员 PowerShell 执行下列命令；如果之前已有值，则恢复原类型及原值，不要删除组织原有策略。

~~~powershell
reg delete "HKLM\SOFTWARE\Policies\Google\Chrome" /v PreferSlowKexAlgorithms /f
~~~

- 在 chrome://policy 重新加载策略并完全重启 Chrome。
- 若导入了 TEST CA，按核对过的指纹从对应信任库移除，仅删除本实验 CA；移除本次新增 DNS/hosts 记录。
- 确认没有服务继续引用实验密钥，再清理本次生成的目录。私钥不得上传仓库。证书过期不会自动停止 NGINX；正常验证的客户端应拒绝过期证书。需要重复实验时使用新目录并重新签发、更新配置与信任根。

## 参考资料

- [OpenSSL 3.5 SSL_CONF_cmd](https://docs.openssl.org/3.5/man3/SSL_CONF_cmd/)
- [OpenSSL 3.5 s_client](https://docs.openssl.org/3.5/man1/openssl-s_client/)
- [NGINX ssl_conf_command](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_conf_command)
- [Chrome 企业策略 PreferSlowKexAlgorithms](https://chromeenterprise.google/policies/#PreferSlowKexAlgorithms)
- [Chrome Enterprise 发行说明](https://support.google.com/chrome/a/answer/10314655)
- [Chromium 策略实现测试](https://chromium.googlesource.com/chromium/src/+/d7b3908441fac0fe6a801083bb92e0c9389c32f6/chrome/browser/policy/policy_network_browsertest.cc)
- [IANA TLS Supported Groups](https://www.iana.org/assignments/tls-parameters/tls-parameters.xhtml#tls-parameters-8)

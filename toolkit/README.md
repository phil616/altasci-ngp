# AltasCI NGP Toolkit

后量子密码学基础设施运维与验证工具集合。新增工具可独立放在本目录，配套文档集中在本 README 或独立 Markdown 中。

## HTTPS 后量子支持探测

`https-pqc-probe.sh` 使用 OpenSSL 发起真实 TLS 握手，分别验证密钥交换、服务器握手签名和服务器发送的 X.509 证书。无需安装 Python、OQS 或任何服务端 Agent；不发送 HTTP 请求、不修改目标配置。仅对有权测试的目标使用。

### 依赖与执行

Linux、Bash、GNU coreutils（timeout、mktemp 等）、awk、grep，以及 OpenSSL 3.5 或更新版本。以当前启用的 provider 提供的 TLS 算法列表为准；仅安装 ML-KEM 密码学原语并不代表 TLS 支持。

```bash
openssl version
openssl list -tls1_3 -tls-groups
openssl list -tls-signature-algorithms

cd toolkit
./https-pqc-probe.sh https://example.com
./https-pqc-probe.sh --timeout 5 https://example.com:8443/path
./https-pqc-probe.sh --ca-file /path/to/root-ca.pem https://internal.example.com
OPENSSL_BIN=/opt/pqc/openssl/bin/openssl ./https-pqc-probe.sh https://example.com
```

如果自编译的 OpenSSL 还需要动态库或 provider 配置，先按本地安装方式配置 LD_LIBRARY_PATH、OPENSSL_MODULES 等环境变量。Ubuntu 24.04 自带的 OpenSSL 3.0 通常不能运行本工具的 PQC 探测；工具会报本地能力错误而不是将目标判为不支持。URL 路径、查询参数和片段不参与 TLS 检测；支持域名、IPv4、带方括号的 IPv6、自定义端口（默认 443）。域名自动传入 SNI；IP 不发送 SNI，验证 IP SAN。IDN 请先转换为 ASCII Punycode。

### 探测过程

1. 默认 TLS 握手（按本地 OpenSSL 策略协商，可回退）及独立 TLS 1.2 握手。
2. TLS 1.3 单独限制传统组 X25519、secp256r1、secp384r1。
3. TLS 1.3 单独限制混合组 X25519MLKEM768、SecP256r1MLKEM768、SecP384r1MLKEM1024；另探测列表中实际可用的新组及历史 X25519Kyber768Draft00（历史草案组不等价于标准 ML-KEM）。不允许传统组作为备选。
4. TLS 1.3 单独限制纯 ML-KEM 组 MLKEM512、MLKEM768、MLKEM1024。
5. 分别限制 ML-DSA-44/65/87 握手签名，并将已成功的 PQ 密钥交换组与本机可用的 ML-DSA 签名组合测试，以验证两者是否能在同一握手中使用。
6. 对每次成功的握手显示实际协议、密码套件、协商组、握手签名、证书验证结果，以及对端发送的证书的公钥算法和签发签名算法。cert-1.pem 表示叶证书，后续编号为服务器发送顺序，不代表已验证的信任路径。

### 如何判断支持程度

下表是运维判读维度而非官方安全评级；各维度独立，不应把不同握手的结果拼接为一个“完全 PQC”结论。

| 观察结果 | 含义 |
| --- | --- |
| classical 密钥交换 | 该握手仍使用传统密钥交换 |
| hybrid-pqc 密钥交换 | 该握手使用传统密钥交换与后量子 KEM 的混合组 |
| pure-pqc 密钥交换 | 该握手使用纯 ML-KEM 组 |
| pure-pqc 握手签名 | 服务器使用已识别的 PQ 签名算法完成 TLS 握手 |
| PQ 密钥交换 + pure-pqc 握手签名 | 同一次握手中确认两个维度具备 PQ 能力 |
| 证书公钥、签发签名均为 PQ | 仅说明这些被发送的证书的算法；仍需检查实际构建的信任路径和信任锚策略 |
| unknown | 无法识别或没有输出，不等于传统或不支持 |

例如，一个站点可能在默认握手中协商 X25519MLKEM768，同时使用 ECDSA 或 RSA 握手签名和传统 CA。这代表混合后量子密钥交换已经可用，但身份认证仍未迁移。即使 TLS 密钥交换和服务器握手签名均为纯 PQ，也不能仅凭这一点证明整个 PKI 已完成 PQC 迁移。

AES-128、AES-256 或 ChaCha20 等 TLS 密码套件是独立的对称密码维度；不会因为名称中有 AES-256 就判断该 HTTPS 支持 PQC。

### 状态与返回码

- CONFIRMED：OpenSSL 退出码为 0 且报告已协商的有效 TLS 密码套件。限制单个组时无传统组备选。
- LOCAL UNAVAILABLE：本机 TLS 算法列表没有对应算法，跳过；不能作为远端不支持的证据。
- NOT CONFIRMED / TIMEOUT：握手未确认，可能是算法不匹配、网络故障、证书要求、TLS 策略或超时。
- Certificate verification：0 (ok) 表示本次 OpenSSL 使用指定或默认信任库且名称检查通过；非零表示未验证成功。工具故意不使用 -verify_return_error，以便对自签名和内部 CA 进行能力探测，因此 CONFIRMED 不代表可信身份认证。
- 退出码 0：至少一次 TLS 握手确认；1：所有握手均未确认；2：输入、依赖或本地能力错误。退出码 0 不表示支持 PQC，不应直接作为 PQC 合规门槛。

汇总是成功握手次数而非不同算法数量。零次仅表示没有确认。每次握手有独立超时（默认 8 秒，可设 1–120 秒），总耗时取决于本地算法数与目标响应。

### 边界与注意事项

- 仅检测当前网络路径、当前 SNI、当前 TLS 客户端及目标端口看到的 TLS 终止点。CDN、反向代理、负载均衡后的回源链路和其他节点需要独立检查。
- 不检查 HTTP 内容、HTTP/3/QUIC、mTLS 客户端认证、OCSP/CRL、实际验证路径中未发送的根 CA 或交叉签发证书。必须提供客户端证书的目标可能无法完成握手。
- 签名算法限制可能同时影响证书链选择；失败不证明服务端无 PQ 证书。混合/复合签名及非本工具识别的算法保留原始名称并标记 unknown，不进行猜测。
- 这是有限候选组与签名的主动探测，而非所有 TLS 算法的穷举。只对成功协商的算法给出正面结论；未确认需结合网络和服务端配置复查。
- 握手原始输出可能含会话材料，仅保存在权限受限的临时目录中，退出时清理，不直接打印完整输出。不要将此工具用于发送敏感业务数据。

### 参考

- [OpenSSL 3.5 s_client](https://docs.openssl.org/3.5/man1/openssl-s_client/)
- [OpenSSL 3.5 list](https://docs.openssl.org/3.5/man1/openssl-list/)
- [OpenSSL 3.5 SSL_CONF_cmd](https://docs.openssl.org/3.5/man3/SSL_CONF_cmd/)
- [OpenSSL 3.5 TLS groups](https://docs.openssl.org/3.5/man3/SSL_CTX_set1_curves/)

## 纯后量子 HTTPS 实验

[纯后量子 HTTPS 实验部署（TEST ONLY）](./pure-pqc-https/README.md)：交互式 ML-DSA CA 与 HTTPS 证书签发、独立纯 ML-KEM-1024 NGINX 配置、Chrome 企业策略及故障排查。

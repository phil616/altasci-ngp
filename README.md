# AltasCI 下一代后量子密码学公钥基础设施项目

Next Generation post-quantum cryptography Public key infrastructure

下一代后量子加密学公钥基础设施，旨在实现一系列对抗量子计算机带来的密码学挑战的工程项目。

## 背景

继承自DreamReflex NGP，AI发展加速了传统密码学的升级。详见文档。该项目形式是一系列文档和关联项目，用于指导在工程应用中如何使用后量子密码学以抵抗量子计算机带来的安全挑战。

## 相关文章或标注

1. 2024.08 NIST 正式发布后量子密码学标准: 发布 ML-KEM、ML-DSA、SLH-DSA，全球密码学基础设施开始进入正式迁移阶段。
2. 2025.05 Google 降低 RSA-2048 量子破解资源估算 研究表明，在特定假设下，约 100 万个有噪声的物理量子比特理论上可在一周内分解 RSA-2048，远低于此前的资源估算。这不是已经实现的破解。
3. 2026.07 Claude Mythos 取得密码分析研究突破: 改进了针对 HAWK 后量子签名候选算法的攻击，并发现针对缩减至七轮的 AES-128 的改进攻击。完整 AES 尚未因此失效。
4. 2026.11 Claude 解开 NIST 椭圆曲线参数来源之谜: AI 发现了部分标准椭圆曲线种子的生成来源。这属于数学和历史研究成果，并非 ECDSA 破解。 --Anthropic
5. 2026.11 Anthropic 向密码学专家秘密披露格密码学研究: 研究成果交由后来组成 CIRG（密码学事件审查小组）的专家进行评估。
6. 2026.11 Anthropic 公开四篇格密码学论文: 提出新的理论量子密码分析算法，涉及结构化格问题，但无法实际破解现行 NIST 后量子标准。
7. 2026.12 NSA、CISA 与美国国家网络总监办公室发布紧急声明: 确认收到影响部分现行密码系统的新发现，要求立即加快 PQC 迁移。
8. 2026.12 九家科技巨头联合响应: Amazon、Anthropic、Apple、Cloudflare、Google、Meta、Microsoft、OpenAI、Oracle 共同支持加速迁移。
9. 2026.12 Google、Mozilla、Cloudflare 宣布加快升级: Google 开始推动淘汰 P-256 CA，Mozilla 提升传统密码算法的过渡要求，Cloudflare 将全面后量子化目标从 2029 年提前到 2027 年。
10. 2026.12 OpenAI 与 Anthropic 确认另一组未公开的数学弱点: 分别发现了现有密码学底层数学中的弱点，并共同将内部系统迁移目标提前到 2027 年上半年。
11. 2026.12 Anthropic 扩大密码分析方面的模型使用限制: 限制利用 Claude 开发针对广泛使用的密码系统的新型或改进破解方法。

## 项目目标

1. 建立符合后量子标准的CA机构和基础设施，详见[后量子CA](./docs/后量子CA.md)，目前完成了纯后量子CA的构建和测试。
2. 建立符合后量子标准的通信信道，详见[后量子信道基础设施](./docs/后量子信道基础设施.md)，根据stunnel完成了支持纯PQC的mTLS隧道。
3. 建立符合后量子标准的Web基础设施，详见[后量子Web基础设施](./docs/后量子Web基础设施.md)，目前nginx和OpenResty主流已经支持PQC证书。
4. 建立符合后量子标准的密码学工具，详见[后量子密码学工具](./docs/后量子密码学工具.md)，目前纯后量子工具和生态基本满足需求。
5. 其他目标

## 具体项目列表

1. [altasci-pqc-stunnel](https://github.com/phil616/altasci-pqc-stunnel) - 内置OpenSSL的支持纯后量子的Stunnel mTLS隧道
2. [altasci-pqc-lab](https://github.com/phil616/altasci-pqc-lab) - AltasCI的后量子实验室，构建纯后量子的CA机构
3. [altasci-trust-certs](https://github.com/phil616/altasci-trust-certs) - AltasCI公开的证书库

## 注意事项

1. 关于混合后量子的并轨问题：在浏览器服务商或CA服务商尚未明确推进激进的纯后量子密码学前，暂不考虑强制并轨，而是只推荐升级至更具兼容性的混合PQC，纯PQC作为实验性方案。
2. 关于HQC和双后量子混合（PQ-PQ Hybrid）问题：在没有国家级机构明确推进双后量子混合规范前，不做考虑。

## License

[![License: CC BY 4.0](https://img.shields.io/badge/License-CC_BY_4.0-blue.svg)](https://creativecommons.org/licenses/by/4.0/)

Copyright © 2026 @phil616

Unless otherwise specified, all documentation in this
repository is licensed under the Creative Commons
Attribution 4.0 International License (CC BY 4.0).

https://creativecommons.org/licenses/by/4.0/

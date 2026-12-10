# 纯后量子 PKI 建设方案

## 方案概述

基于 OpenBao 进行二次开发，构建独立的纯后量子 PKI 管理平台，暂不考虑混合后量子密码学方案。

OpenBao 是由 Linux Foundation 旗下 OpenSSF 托管的开源安全基础设施，采用 MPL-2.0 许可证，允许商业使用及二次开发。

## 技术方案

- **核心引擎：** OpenBao PKI Secrets Engine。
- **密码学算法：** ML-DSA-44、ML-DSA-65、ML-DSA-87（FIPS 204）。
- **CA 架构：** 离线 Root CA 与在线 Issuing CA。
- **管理方式：** 自研 Web 管理界面，通过 OpenBao API 完成全部日常 PKI 操作。
- **数据存储：** OpenBao 原生加密存储及 Raft。
- **吊销机制：** CRL，暂不使用 OCSP。

## 开发原则

对 OpenBao 进行功能裁剪，移除非必要模块，保留 PKI、身份认证、权限控制、加密存储、审计及备份恢复机制。

利用 Codex 完成 Web 界面、API 封装及业务逻辑开发，不自行实现或修改核心密码学逻辑，不引入 OpenSSL 等额外的密码学运行依赖。

## 建设目标

实现纯后量子 CA 创建、证书签发、CSR 管理、证书吊销、密钥管理及 CA 生命周期管理的全面 Web 化，形成独立、轻量、可维护的纯后量子 PKI 平台，并持续跟进 OpenBao 上游安全更新。

正式投入生产前，完成证书链、吊销机制、备份恢复及客户端兼容性验证。
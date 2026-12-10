# OpenSSH 混合后量子支持检查与密钥生成指南

## **1. 判断标准**

OpenSSH 的混合后量子密码学主要涉及以下算法：

| 算法标识                                 | 用途   | 混合算法                |
| ------------------------------------ | ---- | ------------------- |
| `mlkem768x25519-sha256`              | 密钥交换 | ML-KEM-768 + X25519 |
| `sntrup761x25519-sha512`             | 密钥交换 | SNTRUP761 + X25519  |
| `sntrup761x25519-sha512@openssh.com` | 密钥交换 | SNTRUP761 + X25519  |
| `ssh-mldsa44-ed25519`                | 身份认证 | ML-DSA-44 + Ed25519 |

OpenSSH 9.9 引入 ML-KEM 混合密钥交换，10.0 默认启用，10.6 正式启用 ML-DSA-44 + Ed25519 混合签名。

[image](https://www.google.com/s2/favicons?domain=https://www.openssh.org\&sz=32)

openssh.org+1



本文仅考虑混合后量子密码学，不考虑纯后量子算法及实验性签名格式。

## **2. Linux OpenSSH 支持检查**

### **2.1 SSH 客户端检查**

检查版本：

```
ssh -V
```

检查混合后量子密钥交换：

```
ssh -Q kex | grep -E 'mlkem|sntrup'
```

检查混合后量子身份认证：

```
ssh -Q key | grep -x 'ssh-mldsa44-ed25519'
```

对应命令有输出，代表客户端支持相应的混合后量子算法。

### **2.2 SSH 服务端检查**

检查版本：

```
sudo sshd -V
```

检查混合后量子密钥交换：

```
sudo sshd -T | grep '^kexalgorithms ' | grep -E 'mlkem|sntrup'
```

检查混合后量子服务器身份认证：

```
sudo sshd -T | grep '^hostkeyalgorithms ' | grep 'ssh-mldsa44-ed25519'
```

检查混合后量子用户身份认证：

```
sudo sshd -T | grep '^pubkeyacceptedalgorithms ' | grep 'ssh-mldsa44-ed25519'
```

检查混合后量子服务器主机密钥：

```
sudo ls -l /etc/ssh/ssh_host_mldsa44_ed25519_key*
```

注意：`sshd -T` 检查的是服务端有效配置，支持算法不代表已经生成并加载了对应的主机密钥。

### **2.3 Linux 一键检查脚本**

```
echo "=== OpenSSH Client ==="
ssh -V

echo "Hybrid PQC Key Exchange:"
ssh -Q kex | grep -E 'mlkem|sntrup' || echo "NOT SUPPORTED"

echo "Hybrid PQC Authentication:"
ssh -Q key | grep -x 'ssh-mldsa44-ed25519' || echo "NOT SUPPORTED"

echo
echo "=== OpenSSH Server ==="
sudo sshd -V

CONFIG=$(sudo sshd -T)

echo "Hybrid PQC Key Exchange:"
echo "$CONFIG" | grep '^kexalgorithms ' |
    grep -E 'mlkem|sntrup' || echo "NOT ENABLED"

echo "Hybrid PQC Host Authentication:"
echo "$CONFIG" | grep '^hostkeyalgorithms ' |
    grep 'ssh-mldsa44-ed25519' || echo "NOT ENABLED"

echo "Hybrid PQC User Authentication:"
echo "$CONFIG" | grep '^pubkeyacceptedalgorithms ' |
    grep 'ssh-mldsa44-ed25519' || echo "NOT ENABLED"

echo "Hybrid PQC Host Key:"
sudo test -f /etc/ssh/ssh_host_mldsa44_ed25519_key &&
    echo "EXISTS" || echo "NOT FOUND"
```

## **3. Windows OpenSSH 支持检查**

以下命令均在 PowerShell 中执行，无需管理员权限。

### **3.1 检查版本及安装路径**

```
ssh -V
Get-Command ssh.exe, ssh-keygen.exe
```

### **3.2 检查混合后量子支持**

检查密钥交换：

```
ssh -Q kex | Select-String 'mlkem|sntrup'
```

检查身份认证：

```
ssh -Q key | Select-String '^ssh-mldsa44-ed25519$'
```

### **3.3 Windows 一键检查脚本**

```
Write-Host "=== OpenSSH Client ==="
ssh -V

Write-Host "`nHybrid PQC Key Exchange:"
$Kex = ssh -Q kex | Select-String 'mlkem|sntrup'

if ($Kex) {
    $Kex
} else {
    Write-Host "NOT SUPPORTED"
}

Write-Host "`nHybrid PQC Authentication:"
$Key = ssh -Q key | Select-String '^ssh-mldsa44-ed25519$'

if ($Key) {
    $Key
} else {
    Write-Host "NOT SUPPORTED"
}
```

## **4. Linux 混合后量子密钥生成**

### **4.1 生成密钥对**

确保 OpenSSH 支持 `ssh-mldsa44-ed25519`。

```
mkdir -p ~/.ssh
chmod 700 ~/.ssh

ssh-keygen -t mldsa44-ed25519 \
    -a 100 \
    -C "AltasCI-PQC-SSH" \
    -f ~/.ssh/id_mldsa44_ed25519
```

生成文件：

| 文件                              | 用途 |
| ------------------------------- | -- |
| `~/.ssh/id_mldsa44_ed25519`     | 私钥 |
| `~/.ssh/id_mldsa44_ed25519.pub` | 公钥 |

### **4.2 验证密钥**

```
ssh-keygen -lf ~/.ssh/id_mldsa44_ed25519.pub
```

检查算法类型：

```
awk '{print $1}' ~/.ssh/id_mldsa44_ed25519.pub
```

预期输出：

```
ssh-mldsa44-ed25519
```

### **4.3 部署与使用**

部署公钥：

```
ssh-copy-id -i ~/.ssh/id_mldsa44_ed25519.pub user@server
```

使用私钥连接：

```
ssh -i ~/.ssh/id_mldsa44_ed25519 user@server
```

### **4.4 生成服务端混合后量子主机密钥**

```
sudo ssh-keygen -t mldsa44-ed25519 \
    -N "" \
    -f /etc/ssh/ssh_host_mldsa44_ed25519_key
```

生成后应检查 `sshd_config` 是否加载该密钥，并验证配置后重新加载服务。

```
sudo sshd -t
sudo systemctl reload ssh
```

## **5. Windows 混合后量子密钥生成**

### **5.1 生成密钥对**

确保当前 Windows OpenSSH 支持正式的混合后量子签名算法。

```
New-Item -ItemType Directory -Force "$env:USERPROFILE\.ssh"

ssh-keygen -t mldsa44-ed25519 `
    -a 100 `
    -C "AltasCI-PQC-SSH" `
    -f "$env:USERPROFILE\.ssh\id_mldsa44_ed25519"
```

生成文件：

```
%USERPROFILE%\.ssh\id_mldsa44_ed25519
%USERPROFILE%\.ssh\id_mldsa44_ed25519.pub
```

### **5.2 验证密钥**

```
ssh-keygen -lf "$env:USERPROFILE\.ssh\id_mldsa44_ed25519.pub"
```

检查算法类型：

```
(Get-Content "$env:USERPROFILE\.ssh\id_mldsa44_ed25519.pub").Split(' ')[0]
```

预期输出：

```
ssh-mldsa44-ed25519
```

### **5.3 使用私钥连接**

将公钥部署至服务器的 `authorized_keys` 后执行：

```
ssh -i "$env:USERPROFILE\.ssh\id_mldsa44_ed25519" user@server
```

如果生成密钥时提示 `unknown key type`，说明当前 OpenSSH 构建尚不支持该算法，需要升级 OpenSSH。

## **6. 实际连接验证**

Linux 和 Windows 均可执行：

```
ssh -v user@server
```

检查连接日志是否包含以下算法：

```
kex: algorithm: mlkem768x25519-sha256
kex: host key algorithm: ssh-mldsa44-ed25519
```

同时检查用户公钥认证日志中是否使用了 `ssh-mldsa44-ed25519` 签名并成功认证。

## **7. 评估结论**

| 混合后量子密钥交换 | 混合后量子身份认证 | 评估结果       |
| --------- | --------- | ---------- |
| 不支持       | 不支持       | 不支持混合 PQC  |
| 支持        | 不支持       | 部分支持混合 PQC |
| 不支持       | 支持        | 部分支持混合 PQC |
| 支持        | 支持        | 支持完整混合 PQC |

完整混合后量子连接要求密钥交换、服务器身份认证、用户身份认证三个环节均实际使用混合后量子算法。

以上命令依据官方文档编写，未在目标设备上实际执行，最终以设备检查结果为准。

## **8. 官方参考资料**

- [OpenSSH 官方发布记录](https://www.openssh.org/releasenotes.html?utm_source=chatgpt.com)
- [OpenSSH 后量子密码学说明](https://www.openssh.org/pq.html?utm_source=chatgpt.com)
- [OpenSSH Linux 源码](https://github.com/openssh/openssh-portable?utm_source=chatgpt.com)
- [OpenSSH Windows 发布页面](https://github.com/PowerShell/Win32-OpenSSH/releases?utm_source=chatgpt.com)
- [ssh-keygen 官方手册](https://man.openbsd.org/ssh-keygen?utm_source=chatgpt.com)
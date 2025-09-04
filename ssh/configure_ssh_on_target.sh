#!/bin/bash

# 目标服务器SSH密钥登录配置脚本
# 功能：在目标服务器上配置必要的目录、文件和权限，使用内置的公钥
# 使用方法：在目标服务器上以root身份运行

# 内置的公钥（请替换为实际的公钥内容）
# 注意：公钥应是单行内容，确保没有换行符
PUBLIC_KEY="ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDwg02h9LeurPB+q9mEmGzbBdZmt0Mo3bGU8eMCIQDyk9A3ZprDtVoHZMX2jpmrF/xRuS0P3Rqb5VNavo2PT38rlwD4vS198kIGjEr7Hp/1R8d84fkRCSE8natZOrnzdnThV5wpoiZ7A9uKx7/6hEY/Xi7HRY8hJTj2hevzT08iJ0uOy8Zca2GP+qVxaoB8yT9ao9pFVBoqARzbwTnEi6PCWRH3QhdaOOiEl24TLXMLpVUfMD993Gnx0YDEbpNZzFExRxQeuevj9981qZv0Ylpq0z07+oksxKg7hmwmBfUZ28J+xVj6NxVn8V5Oqj2jUAWi3OdbKsB0UT3e87bYVal8rJfVFIxE+CwyKfQSm7KI44Nmy8Xjkb1Yk7XUpRMrtAELxC5ia3duJtk2u9CWBsL9/5gMPgaI0hdlxO3CBmDd2CgZwoIdRSgdsSytrotW5BWbV/Rs35Op6THW5iS+BExMwK0F1TYPm17RxZ3RItbh7zt1IG6BqNndxFsXaeV1WuU= root@ubuntu"

# 配置参数
SSH_DIR="/root/.ssh"
AUTHORIZED_KEYS="$SSH_DIR/authorized_keys"

# 检查是否以root用户运行
if [ "$(id -u)" -ne 0 ]; then
    echo "错误：此脚本必须以root用户运行"
    exit 1
fi

# 创建.ssh目录（如果不存在）并设置正确权限
create_ssh_directory() {
    if [ ! -d "$SSH_DIR" ]; then
        echo "创建.ssh目录: $SSH_DIR"
        mkdir -p "$SSH_DIR"
    fi
    
    # 设置目录权限为700（必须严格设置）
    echo "设置.ssh目录权限为700"
    chmod 700 "$SSH_DIR"
}

# 配置authorized_keys文件
configure_authorized_keys() {
    # 检查文件是否存在，不存在则创建
    if [ ! -f "$AUTHORIZED_KEYS" ]; then
        echo "创建authorized_keys文件: $AUTHORIZED_KEYS"
        touch "$AUTHORIZED_KEYS"
    fi
    
    # 检查公钥是否已存在于文件中
    if grep -qF "$PUBLIC_KEY" "$AUTHORIZED_KEYS"; then
        echo "公钥已存在于authorized_keys中，无需重复添加"
    else
        echo "添加公钥到authorized_keys"
        echo "$PUBLIC_KEY" >> "$AUTHORIZED_KEYS"
    fi
    
    # 设置文件权限为600（必须严格设置）
    echo "设置authorized_keys文件权限为600"
    chmod 600 "$AUTHORIZED_KEYS"
}

# 优化SSH服务配置（可选）
optimize_sshd_config() {
    echo "优化SSH服务配置..."
    SSHD_CONFIG="/etc/ssh/sshd_config"
    
    # 备份配置文件
    if [ ! -f "$SSHD_CONFIG.bak" ]; then
        cp "$SSHD_CONFIG" "$SSHD_CONFIG.bak"
        echo "已备份原始SSH配置到 $SSHD_CONFIG.bak"
    fi
    
    # 启用公钥认证
    sed -i 's/^#*PubkeyAuthentication.*/PubkeyAuthentication yes/' "$SSHD_CONFIG"
    
    # 禁用密码认证（可选，根据安全需求决定）
    # 注意：确保密钥登录正常工作后再启用此选项
    # sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication no/' "$SSHD_CONFIG"
    
    # 重启SSH服务使配置生效
    if command -v systemctl &> /dev/null; then
        systemctl restart sshd
    elif command -v service &> /dev/null; then
        service sshd restart
    else
        /etc/init.d/sshd restart
    fi
    
    echo "SSH服务配置已更新并重启"
}

# 验证配置
verify_configuration() {
    echo "验证SSH密钥配置..."
    
    # 检查目录权限
    DIR_PERMS=$(stat -c "%a" "$SSH_DIR")
    if [ "$DIR_PERMS" -ne 700 ]; then
        echo "警告：.ssh目录权限不正确，当前为$DIR_PERMS，应为700"
    else
        echo ".ssh目录权限检查通过"
    fi
    
    # 检查文件权限
    FILE_PERMS=$(stat -c "%a" "$AUTHORIZED_KEYS")
    if [ "$FILE_PERMS" -ne 600 ]; then
        echo "警告：authorized_keys文件权限不正确，当前为$FILE_PERMS，应为600"
    else
        echo "authorized_keys文件权限检查通过"
    fi
    
    # 检查公钥是否存在
    if grep -qF "$PUBLIC_KEY" "$AUTHORIZED_KEYS"; then
        echo "公钥存在性检查通过"
    else
        echo "错误：公钥未正确添加到authorized_keys"
    fi
}

# 主流程
echo "===== 开始配置目标服务器SSH密钥登录 ====="
create_ssh_directory
configure_authorized_keys
optimize_sshd_config
verify_configuration
echo "===== 配置完成 ====="
echo "提示：如果选择了禁用密码认证，请先测试密钥登录是否正常"
    
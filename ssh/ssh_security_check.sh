#!/bin/bash
# SSH安全专项检查脚本（应急响应专用）
# 功能：全面检查SSH配置、连接记录、密钥文件和相关安全设置
# 使用方法：以root权限运行，结果保存到日志文件

# 配置
LOG_FILE="ssh_security_check_$(date +%Y%m%d_%H%M%S).log"
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # 无颜色

# 初始化日志
echo "===== SSH安全检查日志 - $(date) =====" > $LOG_FILE
echo "系统信息: $(uname -a)" >> $LOG_FILE
echo "主机名: $(hostname)" >> $LOG_FILE
echo "======================================" >> $LOG_FILE
echo "" >> $LOG_FILE

# 输出到控制台和日志
log() {
    echo -e "$1"
    echo -e "$1" | sed -r "s/\x1B\[([0-9]{1,3}(;[0-9]{1,2})?)?[mGK]//g" >> $LOG_FILE
}

# 分隔符
separator() {
    log "--------------------------------------"
}

# 1. SSH服务基本信息检查
check_sshd_service() {
    log "\n${YELLOW}[+] 检查SSH服务状态${NC}"
    
    log "SSH服务状态:"
    if command -v systemctl &> /dev/null; then
        systemctl status sshd --no-pager | grep -E 'Active:|Loaded:'
    elif command -v service &> /dev/null; then
        service sshd status | grep -E 'running|stopped'
    else
        log "${RED}[-] 无法检查SSH服务状态${NC}"
    fi
    
    log "\nSSH服务进程信息:"
    ps aux | grep -E 'sshd|ssh' | grep -v grep
    
    log "\nSSH服务版本:"
    ssh -V 2>&1
}

# 2. SSH配置文件检查
check_sshd_config() {
    log "\n${YELLOW}[+] 检查SSH配置文件安全设置${NC}"
    local config_file="/etc/ssh/sshd_config"
    
    if [ ! -f "$config_file" ]; then
        log "${RED}[-] 未找到SSH配置文件: $config_file${NC}"
        return
    fi
    
    log "配置文件权限和属性:"
    ls -la "$config_file"
    getfacl "$config_file" 2>/dev/null
    
    log "\n关键安全配置检查:"
    # 检查Root登录权限
    local permit_root=$(grep -v '^#' "$config_file" | grep -E '^PermitRootLogin' | awk '{print $2}')
    if [ "$permit_root" = "yes" ] || [ -z "$permit_root" ]; then
        log "${RED}[-] 允许Root直接登录: PermitRootLogin $permit_root${NC}"
    else
        log "PermitRootLogin: $permit_root ${GREEN}[安全]${NC}"
    fi
    
    # 检查密码认证
    local password_auth=$(grep -v '^#' "$config_file" | grep -E '^PasswordAuthentication' | awk '{print $2}')
    if [ "$password_auth" = "yes" ] || [ -z "$password_auth" ]; then
        log "${YELLOW}[!] 启用密码认证: PasswordAuthentication $password_auth${NC}"
    else
        log "PasswordAuthentication: $password_auth ${GREEN}[安全]${NC}"
    fi
    
    # 检查公钥认证
    local pubkey_auth=$(grep -v '^#' "$config_file" | grep -E '^PubkeyAuthentication' | awk '{print $2}')
    if [ "$pubkey_auth" != "yes" ] && [ -n "$pubkey_auth" ]; then
        log "${RED}[-] 禁用公钥认证: PubkeyAuthentication $pubkey_auth${NC}"
    else
        log "PubkeyAuthentication: $pubkey_auth ${GREEN}[安全]${NC}"
    fi
    
    # 检查允许的用户/组
    local allow_users=$(grep -v '^#' "$config_file" | grep -E '^AllowUsers')
    local allow_groups=$(grep -v '^#' "$config_file" | grep -E '^AllowGroups')
    if [ -z "$allow_users" ] && [ -z "$allow_groups" ]; then
        log "${YELLOW}[!] 未限制允许登录的用户/组${NC}"
    else
        log "AllowUsers: $allow_users"
        log "AllowGroups: $allow_groups"
    fi
    
    # 检查登录超时设置
    local login_grace=$(grep -v '^#' "$config_file" | grep -E '^LoginGraceTime' | awk '{print $2}')
    if [ -z "$login_grace" ] || [ "$login_grace" -gt 60 ]; then
        log "${YELLOW}[!] 登录超时时间过长: LoginGraceTime $login_grace${NC}"
    else
        log "LoginGraceTime: $login_grace ${GREEN}[安全]${NC}"
    fi
    
    # 检查是否启用X11转发
    local x11_forward=$(grep -v '^#' "$config_file" | grep -E '^X11Forwarding' | awk '{print $2}')
    if [ "$x11_forward" = "yes" ]; then
        log "${YELLOW}[!] 启用了X11转发: X11Forwarding $x11_forward${NC}"
    else
        log "X11Forwarding: $x11_forward ${GREEN}[安全]${NC}"
    fi
}

# 3. SSH连接日志检查
check_ssh_logs() {
    log "\n${YELLOW}[+] 检查SSH连接日志${NC}"
    
    # 确定认证日志文件
    local auth_log=""
    if [ -f "/var/log/secure" ]; then
        auth_log="/var/log/secure"
    elif [ -f "/var/log/auth.log" ]; then
        auth_log="/var/log/auth.log"
    else
        log "${RED}[-] 未找到认证日志文件${NC}"
        return
    fi
    
    log "检查的日志文件: $auth_log"
    
    log "\n最近20条成功登录记录:"
    grep "Accepted" "$auth_log" | tail -n 20
    
    log "\n最近20条失败登录尝试:"
    grep "Failed password" "$auth_log" | tail -n 20
    
    log "\n来源IP的失败登录统计（前10）:"
    grep "Failed password" "$auth_log" | grep -oE '([0-9]+\.){3}[0-9]+' | sort | uniq -c | sort -nr | head -n 10
    
    log "\n异常登录时间模式（凌晨1-5点）:"
    grep "Accepted" "$auth_log" | grep -E ' 0[1-4]:[0-9]{2}:[0-9]{2}' | tail -n 10
    
    log "\n可能的暴力破解痕迹:"
    if grep -q "Failed password" "$auth_log" && [ $(grep "Failed password" "$auth_log" | wc -l) -gt 100 ]; then
        log "${YELLOW}[!] 发现大量失败登录尝试，可能存在暴力破解${NC}"
    fi
}

# 4. SSH密钥文件检查
check_ssh_keys() {
    log "\n${YELLOW}[+] 检查SSH密钥文件${NC}"
    
    # 检查所有用户的.ssh目录
    for user_dir in /home/* /root; do
        if [ -d "$user_dir" ] && [ -d "$user_dir/.ssh" ]; then
            username=$(basename "$user_dir")
            log "\n用户 $username 的.ssh目录:"
            ls -la "$user_dir/.ssh"
            
            # 检查authorized_keys文件
            if [ -f "$user_dir/.ssh/authorized_keys" ]; then
                log "authorized_keys内容（前5行）:"
                head -n 5 "$user_dir/.ssh/authorized_keys"
                
                # 检查文件权限
                key_perms=$(stat -c "%a" "$user_dir/.ssh/authorized_keys")
                if [ "$key_perms" -ne 600 ]; then
                    log "${RED}[-] 权限不安全: authorized_keys 权限为 $key_perms（应为600）${NC}"
                fi
                
                # 检查是否有异常密钥
                if grep -qE 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC' "$user_dir/.ssh/authorized_keys"; then
                    log "${YELLOW}[!] 发现可能的默认或常见密钥${NC}"
                fi
            fi
            
            # 检查known_hosts文件
            if [ -f "$user_dir/.ssh/known_hosts" ]; then
                log "known_hosts中的主机数量: $(wc -l < "$user_dir/.ssh/known_hosts")"
            fi
        fi
    done
    
    # 检查密钥文件权限异常
    log "\n权限异常的.ssh目录:"
    find /home/ /root -name ".ssh" -type d -not -perm 700 -exec ls -ld {} \; 2>/dev/null
    
    log "\n权限异常的authorized_keys文件:"
    find /home/ /root -name "authorized_keys" -type f -not -perm 600 -exec ls -l {} \; 2>/dev/null
}

# 5. SSH端口和网络连接检查
check_ssh_network() {
    log "\n${YELLOW}[+] 检查SSH网络连接和端口${NC}"
    
    log "SSH监听端口:"
    netstat -tulpn 2>/dev/null | grep -E 'sshd|ssh' | grep LISTEN
    
    log "\n当前SSH连接:"
    netstat -tulpn 2>/dev/null | grep -E 'sshd|ssh' | grep ESTABLISHED
    
    log "\n异常的SSH连接（非标准端口）:"
    if ! netstat -tulpn 2>/dev/null | grep -E 'sshd|ssh' | grep -q ':22'; then
        log "${YELLOW}[!] SSH服务未使用标准端口22${NC}"
    fi
    
    log "\n最近的SSH相关网络连接（lastb）:"
    lastb | grep -E 'ssh|sshd' | head -n 10
}

# 6. SSH相关文件完整性检查
check_ssh_files() {
    log "\n${YELLOW}[+] 检查SSH关键文件完整性${NC}"
    
    local ssh_binaries=("/usr/sbin/sshd" "/usr/bin/ssh" "/usr/bin/ssh-keygen")
    
    for bin in "${ssh_binaries[@]}"; do
        if [ -f "$bin" ]; then
            log "\n文件: $bin"
            ls -la "$bin"
            md5sum "$bin" 2>/dev/null
            # 检查是否有异常属性
            if lsattr "$bin" 2>/dev/null | grep -q 'i'; then
                log "${RED}[-] 发现不可变属性: $bin${NC}"
            fi
        else
            log "${RED}[-] 未找到关键文件: $bin${NC}"
        fi
    done
    
    # 检查最近修改的SSH相关文件
    log "\n最近7天内修改的SSH配置文件:"
    find /etc/ssh/ -type f -mtime -7 -print 2>/dev/null
}

# 主函数
main() {
    log "${GREEN}[*] 开始SSH安全专项检查...${NC}"
    
    check_sshd_service
    separator
    
    check_sshd_config
    separator
    
    check_ssh_logs
    separator
    
    check_ssh_keys
    separator
    
    check_ssh_network
    separator
    
    check_ssh_files
    separator
    
    log "${GREEN}[*] SSH安全检查完成，结果已保存到 $LOG_FILE${NC}"
    log "${YELLOW}[!] 重点关注标红项，这些可能存在安全风险${NC}"
}

# 启动检查
main

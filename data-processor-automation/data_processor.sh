#!/bin/bash
# 通用数据处理自动化脚本
# 适用场景：批量数据处理、定时数据清洗、处理结果监控与告警

set -euo pipefail  # 严格模式，增强脚本健壮性

# ===================== 加载配置文件 =====================
load_config() {
    if [ ! -f "config.ini" ]; then
        echo "[ERROR] 配置文件 config.ini 不存在！" >&2
        exit 1
    fi
    # 读取配置文件
    source <(grep -v '^#' config.ini | grep -v '^$' | sed 's/=/="/; s/$/"/; s/^/export /')
}

# ===================== 日志函数（分级） =====================
log_debug() {
    if [ "${LOG_LEVEL}" == "DEBUG" ]; then
        local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
        echo "[DEBUG] ${timestamp} - $1" | tee -a logs/data_process.log
    fi
}

log_info() {
    local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    echo "[INFO] ${timestamp} - $1" | tee -a logs/data_process.log
}

log_error() {
    local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    echo "[ERROR] ${timestamp} - $1" | tee -a logs/data_process.log >&2
}

# ===================== 脚本自检 =====================
self_check() {
    log_info "开始脚本自检..."
    # 检查依赖命令
    local dependencies=("python" "du" "mailx" "grep" "sed")
    for cmd in "${dependencies[@]}"; do
        if ! command -v ${cmd} &> /dev/null; then
            log_error "缺失依赖命令：${cmd}，请先安装！"
            exit 1
        fi
    done
    # 检查日志目录
    if [ ! -d "logs" ]; then
        mkdir -p logs
        log_info "创建日志目录：logs/"
    fi
    # 清理过期日志
    find logs/ -name "*.log" -mtime +${LOG_RETENTION_DAYS} -delete
    log_info "脚本自检完成"
}

# ===================== 邮件告警 =====================
send_alert_email() {
    local subject="数据处理脚本执行失败 - $(date +"%Y-%m-%d %H:%M:%S")"
    local body="脚本执行失败！详情请查看日志：$(pwd)/logs/data_process.log"
    echo -e "${body}" | mailx -s "${subject}" -S smtp="${SMTP_SERVER}:${SMTP_PORT}" -S from="${FROM_EMAIL}" -S smtp-auth=login -S smtp-auth-user="${FROM_EMAIL}" -S smtp-auth-password="${FROM_PASSWORD}" ${TO_EMAIL}
    log_error "已发送告警邮件至：${TO_EMAIL}"
}

# ===================== 核心处理逻辑 =====================
main() {
    # 加载配置+自检
    load_config
    self_check

    log_info "========== 开始数据处理流程 =========="

    # 1. 检查Python脚本
    log_info "检查数据处理脚本：${PYTHON_SCRIPT}"
    if [ ! -f "${PYTHON_SCRIPT}" ]; then
        log_error "脚本不存在：${PYTHON_SCRIPT}"
        send_alert_email
        exit 1
    fi

    # 2. 检查原始数据
    log_info "检查原始数据文件：${RAW_DATA}"
    if [ ! -f "${RAW_DATA}" ]; then
        log_error "原始数据不存在：${RAW_DATA}"
        send_alert_email
        exit 1
    fi

    # 3. 执行数据处理
    log_info "执行数据处理脚本：python ${PYTHON_SCRIPT} ${RAW_DATA} ${OUTPUT_DATA}"
    python ${PYTHON_SCRIPT} ${RAW_DATA} ${OUTPUT_DATA} >> logs/data_process.log 2>&1
    if [ $? -ne 0 ]; then
        log_error "数据处理脚本执行失败"
        send_alert_email
        exit 1
    fi

    # 4. 验证输出
    log_info "验证输出文件：${OUTPUT_DATA}"
    if [ -f "${OUTPUT_DATA}" ]; then
        local file_size=$(du -h ${OUTPUT_DATA} | awk '{print $1}')
        log_info "输出文件生成成功，大小：${file_size}"
    else
        log_error "输出文件未生成"
        send_alert_email
        exit 1
    fi

    log_info "========== 数据处理流程完成 =========="
    exit 0
}

# 启动主函数
main "$@"
#!/bin/bash

################################################################################
# Iceberg 测试环境管理脚本
#
# 功能说明:
# 1. 列出所有测试环境
# 2. 清理指定的测试环境
# 3. 查看环境详情
#
# 作者: Claude Code
# 日期: 2026-01-12
################################################################################

set -e

################################################################################
# 配置
################################################################################

# 工作目录
WORKSPACE_DIR="/Users/heatao/workspace/code/opensource/docker_container/iceberg-docker/image-template"
ENVS_DIR="${WORKSPACE_DIR}/envs"

################################################################################
# 颜色定义
################################################################################

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

################################################################################
# 辅助函数
################################################################################

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_separator() {
    echo "================================================================================"
}

show_usage() {
    cat << EOF
使用方法: $0 <命令> [参数]

命令:
    list, ls                列出所有测试环境
    info <env-name>         查看指定环境的详细信息
    clean <env-name>        清理指定的测试环境
    clean-all               清理所有已停止的测试环境
    prune                   清理所有未使用的 Docker 资源

示例:
    # 列出所有环境
    $0 list

    # 查看环境详情
    $0 info feature-x

    # 清理指定环境
    $0 clean feature-x

    # 清理所有已停止的环境
    $0 clean-all

EOF
}

################################################################################
# 命令: 列出所有环境
################################################################################

cmd_list() {
    print_separator
    log_info "所有测试环境:"
    print_separator

    # 列出容器
    echo ""
    echo "运行中的容器:"
    docker ps --filter "name=spark-iceberg-" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" || echo "  无"

    echo ""
    echo "所有容器 (包括已停止):"
    docker ps -a --filter "name=spark-iceberg-" --format "table {{.Names}}\t{{.Status}}\t{{.CreatedAt}}" || echo "  无"

    # 列出环境目录
    echo ""
    echo "环境目录:"
    if [ -d "${ENVS_DIR}" ]; then
        ls -lh "${ENVS_DIR}" | grep "^d" | awk '{print "  " $9 " (" $6 " " $7 " " $8 ")"}' || echo "  无"
    else
        echo "  目录不存在: ${ENVS_DIR}"
    fi

    # 列出网络
    echo ""
    echo "测试网络:"
    docker network ls --filter "name=iceberg_net_" --format "table {{.Name}}\t{{.Driver}}\t{{.Scope}}" || echo "  无"

    # 列出数据卷
    echo ""
    echo "数据卷:"
    docker volume ls --filter "name=minio-data-" --format "table {{.Name}}\t{{.Driver}}\t{{.Size}}" || echo "  无"

    print_separator
}

################################################################################
# 命令: 查看环境详情
################################################################################

cmd_info() {
    local ENV_NAME=$1

    if [ -z "${ENV_NAME}" ]; then
        log_error "请指定环境名称"
        echo "使用方法: $0 info <env-name>"
        exit 1
    fi

    print_separator
    log_info "环境详情: ${ENV_NAME}"
    print_separator

    # 检查容器
    echo ""
    echo "容器状态:"
    if docker ps -a --filter "name=-${ENV_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep -q "spark-iceberg"; then
        docker ps -a --filter "name=-${ENV_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    else
        echo "  未找到相关容器"
    fi

    # 检查环境目录
    echo ""
    echo "环境目录:"
    ENV_DIR="${ENVS_DIR}/${ENV_NAME}"
    if [ -d "${ENV_DIR}" ]; then
        echo "  路径: ${ENV_DIR}"
        echo "  大小: $(du -sh ${ENV_DIR} | awk '{print $1}')"
        echo ""
        echo "  文件列表:"
        ls -lh "${ENV_DIR}" | tail -n +2 | awk '{print "    " $9 " (" $5 ")"}'
    else
        echo "  目录不存在"
    fi

    # 检查容器日志
    CONTAINER_NAME="spark-iceberg-${ENV_NAME}"
    if docker ps -a --filter "name=${CONTAINER_NAME}" --format "{{.Names}}" | grep -q "${CONTAINER_NAME}"; then
        echo ""
        echo "最近的日志 (最后 10 行):"
        echo "---"
        docker logs --tail 10 "${CONTAINER_NAME}" 2>&1 || echo "  无法获取日志"
        echo "---"
    fi

    print_separator
}

################################################################################
# 命令: 清理指定环境
################################################################################

cmd_clean() {
    local ENV_NAME=$1

    if [ -z "${ENV_NAME}" ]; then
        log_error "请指定环境名称"
        echo "使用方法: $0 clean <env-name>"
        exit 1
    fi

    print_separator
    log_warning "清理环境: ${ENV_NAME}"
    print_separator

    # 确认
    read -p "确认清理环境 '${ENV_NAME}'? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "已取消"
        exit 0
    fi

    # 停止并删除容器
    echo ""
    log_info "停止并删除容器..."
    CONTAINERS=$(docker ps -a --filter "name=-${ENV_NAME}" --format "{{.Names}}" || true)
    if [ -n "${CONTAINERS}" ]; then
        echo "${CONTAINERS}" | xargs -I {} docker stop {} 2>/dev/null || true
        echo "${CONTAINERS}" | xargs -I {} docker rm -f {} 2>/dev/null || true
        log_success "容器已删除"
    else
        log_info "未找到相关容器"
    fi

    # 删除网络
    echo ""
    log_info "删除网络..."
    NETWORK="iceberg_net_${ENV_NAME}"
    if docker network ls --filter "name=${NETWORK}" --format "{{.Name}}" | grep -q "${NETWORK}"; then
        docker network rm "${NETWORK}" 2>/dev/null || true
        log_success "网络已删除"
    else
        log_info "未找到相关网络"
    fi

    # 删除数据卷
    echo ""
    log_info "删除数据卷..."
    VOLUME="minio-data-${ENV_NAME}"
    if docker volume ls --filter "name=${VOLUME}" --format "{{.Name}}" | grep -q "${VOLUME}"; then
        docker volume rm "${VOLUME}" 2>/dev/null || true
        log_success "数据卷已删除"
    else
        log_info "未找到相关数据卷"
    fi

    # 删除环境目录
    echo ""
    log_info "删除环境目录..."
    ENV_DIR="${ENVS_DIR}/${ENV_NAME}"
    if [ -d "${ENV_DIR}" ]; then
        rm -rf "${ENV_DIR}"
        log_success "环境目录已删除"
    else
        log_info "环境目录不存在"
    fi

    print_separator
    log_success "环境 '${ENV_NAME}' 已完全清理"
    print_separator
}

################################################################################
# 命令: 清理所有已停止的环境
################################################################################

cmd_clean_all() {
    print_separator
    log_warning "清理所有已停止的测试环境"
    print_separator

    # 列出所有已停止的容器
    echo ""
    log_info "查找已停止的容器..."
    STOPPED_CONTAINERS=$(docker ps -a --filter "name=spark-iceberg-" --filter "status=exited" --format "{{.Names}}" || true)

    if [ -z "${STOPPED_CONTAINERS}" ]; then
        log_info "未找到已停止的容器"
        exit 0
    fi

    echo "将清理以下容器:"
    echo "${STOPPED_CONTAINERS}"

    # 确认
    echo ""
    read -p "确认清理这些环境? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "已取消"
        exit 0
    fi

    # 清理每个环境
    echo ""
    for CONTAINER in ${STOPPED_CONTAINERS}; do
        # 提取环境名称 (去掉 spark-iceberg- 前缀)
        ENV_NAME=$(echo "${CONTAINER}" | sed 's/spark-iceberg-//')
        log_info "清理环境: ${ENV_NAME}"

        # 删除容器
        docker rm -f "${CONTAINER}" 2>/dev/null || true

        # 尝试删除相关资源
        docker network rm "iceberg_net_${ENV_NAME}" 2>/dev/null || true
        docker volume rm "minio-data-${ENV_NAME}" 2>/dev/null || true

        # 删除环境目录
        ENV_DIR="${ENVS_DIR}/${ENV_NAME}"
        if [ -d "${ENV_DIR}" ]; then
            rm -rf "${ENV_DIR}"
        fi
    done

    print_separator
    log_success "所有已停止的环境已清理"
    print_separator
}

################################################################################
# 命令: 清理未使用的 Docker 资源
################################################################################

cmd_prune() {
    print_separator
    log_warning "清理未使用的 Docker 资源"
    print_separator

    echo ""
    log_info "将清理以下内容:"
    echo "  - 所有已停止的容器"
    echo "  - 所有未使用的网络"
    echo "  - 所有未使用的数据卷"
    echo ""

    # 确认
    read -p "确认执行清理? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "已取消"
        exit 0
    fi

    # 清理容器
    echo ""
    log_info "清理已停止的容器..."
    docker container prune -f

    # 清理网络
    echo ""
    log_info "清理未使用的网络..."
    docker network prune -f

    # 清理数据卷
    echo ""
    log_info "清理未使用的数据卷..."
    docker volume prune -f

    print_separator
    log_success "Docker 资源清理完成"
    print_separator
}

################################################################################
# 主函数
################################################################################

main() {
    if [ $# -eq 0 ]; then
        show_usage
        exit 0
    fi

    COMMAND=$1
    shift

    case "${COMMAND}" in
        list|ls)
            cmd_list
            ;;
        info)
            cmd_info "$@"
            ;;
        clean)
            cmd_clean "$@"
            ;;
        clean-all)
            cmd_clean_all
            ;;
        prune)
            cmd_prune
            ;;
        -h|--help|help)
            show_usage
            ;;
        *)
            log_error "未知命令: ${COMMAND}"
            show_usage
            exit 1
            ;;
    esac
}

main "$@"

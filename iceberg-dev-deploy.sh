#!/bin/bash

################################################################################
# Iceberg 开发环境自动化部署脚本
#
# 功能说明:
# 1. 编译 Iceberg Spark Runtime JAR 包
# 2. 复制 JAR 包到测试目录
# 3. 生成动态配置的 docker-compose 文件
# 4. 可选清理旧的测试环境
# 5. 启动新的隔离测试环境
#
# 作者: Claude Code
# 日期: 2026-01-12
################################################################################

set -e  # 遇到错误立即退出

################################################################################
# 配置部分 - 可根据实际情况修改
################################################################################

# Iceberg 源码目录（默认值）
DEFAULT_ICEBERG_SOURCE_DIR="/Users/heatao/workspace/code/opensource/bigdata_related/iceberg"

# 测试工作目录（默认值）
DEFAULT_WORKSPACE_DIR="/Users/heatao/workspace/code/opensource/docker_container/iceberg-docker/image-template"

# 环境后缀（默认值，用于区分不同的测试环境）
DEFAULT_ENV_SUFFIX="test-$(date +%Y%m%d-%H%M%S)"

# 端口配置（默认值）
DEFAULT_JUPYTER_PORT=8888
DEFAULT_SPARK_UI_PORT=8080
DEFAULT_SPARK_DRIVER_UI_PORT_START=4040
DEFAULT_SPARK_DRIVER_UI_PORT_END=4042
DEFAULT_THRIFT_PORT=10000
DEFAULT_THRIFT_HTTP_PORT=10001
DEFAULT_REST_PORT=8181
DEFAULT_MINIO_CONSOLE_PORT=9001
DEFAULT_MINIO_API_PORT=9000

# 是否跳过编译（默认不跳过）
SKIP_BUILD=false

# JAR 包路径（当 skip-build 时可指定）
JAR_PATH=""

# 是否清理旧环境（默认清理）
CLEAN_OLD_ENV=true

# 是否自动确认清理（默认自动确认）
AUTO_CONFIRM=true

################################################################################
# 颜色输出定义
################################################################################

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

################################################################################
# 辅助函数
################################################################################

# 打印信息
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

# 打印成功信息
log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

# 打印警告信息
log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# 打印错误信息
log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 打印分隔线
print_separator() {
    echo "================================================================================"
}

# 显示使用帮助
show_usage() {
    cat << EOF
使用方法: $0 [选项]

选项:
    -s, --iceberg-source DIR    Iceberg 源码目录
                                默认: ${DEFAULT_ICEBERG_SOURCE_DIR}

    -w, --workspace DIR         测试工作目录
                                默认: ${DEFAULT_WORKSPACE_DIR}

    -e, --env-suffix SUFFIX     环境后缀（用于区分不同测试环境）
                                默认: test-YYYYMMDD-HHMMSS

    -p, --port-base NUMBER      起始端口号（会自动分配所有需要的端口）
                                默认: 使用默认端口配置

    --jupyter-port PORT         Jupyter 端口（默认: 8888）
    --spark-ui-port PORT        Spark Master UI 端口（默认: 8080）
    --spark-driver-ui-port-start PORT  Spark Driver UI 起始端口（默认: 4040）
    --spark-driver-ui-port-end PORT    Spark Driver UI 结束端口（默认: 4042）
    --thrift-port PORT          Thrift 端口（默认: 10000）
    --thrift-http-port PORT     Thrift HTTP 端口（默认: 10001）
    --rest-port PORT            REST 端口（默认: 8181）
    --minio-console-port PORT   MinIO 控制台端口（默认: 9001）
    --minio-api-port PORT       MinIO API 端口（默认: 9000）

    --skip-build                跳过 Iceberg 编译步骤

    --jar-path PATH             指定 JAR 包路径（与 --skip-build 配合使用）
                                默认: 使用默认路径

    -c, --clean                 清理旧的测试环境（自动确认）
                                默认: 启用

    --no-clean                  不清理旧环境（保留之前的容器）

    --interactive               清理前需要用户确认

    -h, --help                  显示此帮助信息

示例:
    # 使用默认配置
    $0

    # 指定环境后缀
    $0 -e dev-feature-x

    # 使用自定义端口
    $0 -e test1 --jupyter-port 9888 --spark-ui-port 9080

    # 跳过编译并清理旧环境
    $0 --skip-build --clean -e daily-test

    # 完整自定义配置
    $0 -s /path/to/iceberg -w /path/to/workspace -e mytest -c

EOF
}

################################################################################
# 参数解析
################################################################################

# 初始化变量
ICEBERG_SOURCE_DIR="${DEFAULT_ICEBERG_SOURCE_DIR}"
WORKSPACE_DIR="${DEFAULT_WORKSPACE_DIR}"
ENV_SUFFIX="${DEFAULT_ENV_SUFFIX}"
JUPYTER_PORT="${DEFAULT_JUPYTER_PORT}"
SPARK_UI_PORT="${DEFAULT_SPARK_UI_PORT}"
SPARK_DRIVER_UI_PORT_START="${DEFAULT_SPARK_DRIVER_UI_PORT_START}"
SPARK_DRIVER_UI_PORT_END="${DEFAULT_SPARK_DRIVER_UI_PORT_END}"
THRIFT_PORT="${DEFAULT_THRIFT_PORT}"
THRIFT_HTTP_PORT="${DEFAULT_THRIFT_HTTP_PORT}"
REST_PORT="${DEFAULT_REST_PORT}"
MINIO_CONSOLE_PORT="${DEFAULT_MINIO_CONSOLE_PORT}"
MINIO_API_PORT="${DEFAULT_MINIO_API_PORT}"

# 解析命令行参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--iceberg-source)
            ICEBERG_SOURCE_DIR="$2"
            shift 2
            ;;
        -w|--workspace)
            WORKSPACE_DIR="$2"
            shift 2
            ;;
        -e|--env-suffix)
            ENV_SUFFIX="$2"
            shift 2
            ;;
        -p|--port-base)
            PORT_BASE="$2"
            JUPYTER_PORT=$((PORT_BASE))
            SPARK_UI_PORT=$((PORT_BASE + 1))
            SPARK_DRIVER_UI_PORT_START=$((PORT_BASE + 2))
            SPARK_DRIVER_UI_PORT_END=$((PORT_BASE + 4))
            THRIFT_PORT=$((PORT_BASE + 5))
            THRIFT_HTTP_PORT=$((PORT_BASE + 6))
            REST_PORT=$((PORT_BASE + 7))
            MINIO_CONSOLE_PORT=$((PORT_BASE + 8))
            MINIO_API_PORT=$((PORT_BASE + 9))
            shift 2
            ;;
        --jupyter-port)
            JUPYTER_PORT="$2"
            shift 2
            ;;
        --spark-ui-port)
            SPARK_UI_PORT="$2"
            shift 2
            ;;
        --spark-driver-ui-port-start)
            SPARK_DRIVER_UI_PORT_START="$2"
            shift 2
            ;;
        --spark-driver-ui-port-end)
            SPARK_DRIVER_UI_PORT_END="$2"
            shift 2
            ;;
        --thrift-port)
            THRIFT_PORT="$2"
            shift 2
            ;;
        --thrift-http-port)
            THRIFT_HTTP_PORT="$2"
            shift 2
            ;;
        --rest-port)
            REST_PORT="$2"
            shift 2
            ;;
        --minio-console-port)
            MINIO_CONSOLE_PORT="$2"
            shift 2
            ;;
        --minio-api-port)
            MINIO_API_PORT="$2"
            shift 2
            ;;
        --skip-build)
            SKIP_BUILD=true
            shift
            ;;
        --jar-path)
            JAR_PATH="$2"
            shift 2
            ;;
        -c|--clean)
            CLEAN_OLD_ENV=true
            shift
            ;;
        --no-clean)
            CLEAN_OLD_ENV=false
            shift
            ;;
        --interactive)
            AUTO_CONFIRM=false
            shift
            ;;
        -h|--help)
            show_usage
            exit 0
            ;;
        *)
            log_error "未知选项: $1"
            show_usage
            exit 1
            ;;
    esac
done

################################################################################
# 环境检查
################################################################################

log_info "开始环境检查..."

# 检查 Docker 是否安装
if ! command -v docker &> /dev/null; then
    log_error "未检测到 Docker，请先安装 Docker"
    exit 1
fi

# 检查 Docker Compose 是否安装
if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
    log_error "未检测到 Docker Compose，请先安装 Docker Compose"
    exit 1
fi

# 确定使用的 docker compose 命令
if docker compose version &> /dev/null 2>&1; then
    DOCKER_COMPOSE_CMD="docker compose"
else
    DOCKER_COMPOSE_CMD="docker-compose"
fi

log_success "Docker 环境检查通过"

################################################################################
# 配置总结
################################################################################

print_separator
log_info "配置总结:"
echo "  Iceberg 源码目录:     ${ICEBERG_SOURCE_DIR}"
echo "  工作目录:             ${WORKSPACE_DIR}"
echo "  环境后缀:             ${ENV_SUFFIX}"
echo "  Jupyter 端口:         ${JUPYTER_PORT}"
echo "  Spark Master UI 端口: ${SPARK_UI_PORT}"
echo "  Spark Driver UI 端口: ${SPARK_DRIVER_UI_PORT_START}-${SPARK_DRIVER_UI_PORT_END}"
echo "  Thrift 端口:          ${THRIFT_PORT}"
echo "  Thrift HTTP 端口:     ${THRIFT_HTTP_PORT}"
echo "  REST 端口:            ${REST_PORT}"
echo "  MinIO Console 端口:   ${MINIO_CONSOLE_PORT}"
echo "  MinIO API 端口:       ${MINIO_API_PORT}"
echo "  跳过编译:             ${SKIP_BUILD}"
echo "  清理旧环境:           ${CLEAN_OLD_ENV}"
print_separator

################################################################################
# 步骤 1: 编译 Iceberg (可选)
################################################################################

# 默认 JAR 名字和路径
DEFAULT_JAR_NAME="iceberg-spark-runtime-3.5_2.12-1.11.0-SNAPSHOT.jar"
DEFAULT_ICEBERG_JAR_SOURCE="${ICEBERG_SOURCE_DIR}/spark/v3.5/spark-runtime/build/libs/${DEFAULT_JAR_NAME}"

# 确定实际使用的 JAR 路径和名字
if [ -n "${JAR_PATH}" ]; then
    # 用户指定了 JAR 路径
    if [ "${SKIP_BUILD}" = false ]; then
        log_warning "指定了 --jar-path，但未设置 --skip-build。将自动启用 --skip-build"
        SKIP_BUILD=true
    fi
    ICEBERG_JAR_SOURCE="${JAR_PATH}"
    JAR_NAME=$(basename "${JAR_PATH}")
else
    # 使用默认 JAR 路径
    JAR_NAME="${DEFAULT_JAR_NAME}"
    ICEBERG_JAR_SOURCE="${DEFAULT_ICEBERG_JAR_SOURCE}"
fi

if [ "${SKIP_BUILD}" = false ]; then
    log_info "步骤 1/6: 编译 Iceberg Spark Runtime..."

    # 检查源码目录是否存在
    if [ ! -d "${ICEBERG_SOURCE_DIR}" ]; then
        log_error "Iceberg 源码目录不存在: ${ICEBERG_SOURCE_DIR}"
        exit 1
    fi

    # 进入源码目录并编译
    cd "${ICEBERG_SOURCE_DIR}"
    log_info "正在编译 Iceberg，这可能需要几分钟时间..."

    if ./gradlew :iceberg-spark:iceberg-spark-runtime-3.5_2.12:assemble -x test; then
        log_success "Iceberg 编译完成"
    else
        log_error "Iceberg 编译失败"
        exit 1
    fi

    # 检查 JAR 文件是否生成
    if [ ! -f "${ICEBERG_JAR_SOURCE}" ]; then
        log_error "未找到编译生成的 JAR 文件: ${ICEBERG_JAR_SOURCE}"
        exit 1
    fi
else
    log_info "步骤 1/6: 跳过编译，使用现有 JAR 文件"

    # 检查 JAR 文件是否存在
    if [ ! -f "${ICEBERG_JAR_SOURCE}" ]; then
        log_error "未找到 JAR 文件: ${ICEBERG_JAR_SOURCE}"
        log_error "请检查 --jar-path 参数是否正确，或移除 --skip-build 选项进行编译"
        exit 1
    fi

    log_success "使用 JAR 文件: ${ICEBERG_JAR_SOURCE}"
fi

################################################################################
# 步骤 2: 创建环境独立目录并复制 JAR 文件
################################################################################

log_info "步骤 2/6: 创建环境目录并复制 JAR 文件..."

# 为每个环境创建独立的子目录
ENV_DIR="${WORKSPACE_DIR}/envs/${ENV_SUFFIX}"
mkdir -p "${ENV_DIR}"

log_info "环境目录: ${ENV_DIR}"

# 复制 JAR 文件到环境目录
ICEBERG_JAR_DEST="${ENV_DIR}/${JAR_NAME}"
if cp "${ICEBERG_JAR_SOURCE}" "${ICEBERG_JAR_DEST}"; then
    log_success "JAR 文件已复制到: ${ICEBERG_JAR_DEST}"
else
    log_error "复制 JAR 文件失败"
    exit 1
fi

################################################################################
# 步骤 3: 生成 docker-compose 和 spark 配置文件
################################################################################

log_info "步骤 3/6: 生成配置文件..."

# 3.1 生成 docker-compose.yml
DOCKER_COMPOSE_FILE="${ENV_DIR}/docker-compose.yml"
DOCKER_COMPOSE_TEMPLATE="${WORKSPACE_DIR}/docker-compose.template.yml"

# 检查模板文件是否存在
if [ ! -f "${DOCKER_COMPOSE_TEMPLATE}" ]; then
    log_error "未找到 docker-compose 模板文件: ${DOCKER_COMPOSE_TEMPLATE}"
    exit 1
fi

# 使用环境变量替换模板中的占位符
export ENV_SUFFIX
export ICEBERG_JAR_PATH="${ICEBERG_JAR_DEST}"
export JUPYTER_PORT
export SPARK_UI_PORT
export SPARK_DRIVER_UI_PORT_START
export SPARK_DRIVER_UI_PORT_END
export THRIFT_PORT
export THRIFT_HTTP_PORT
export REST_PORT
export MINIO_CONSOLE_PORT
export MINIO_API_PORT

# 生成 docker-compose 配置文件
envsubst < "${DOCKER_COMPOSE_TEMPLATE}" > "${DOCKER_COMPOSE_FILE}"
log_success "已生成 docker-compose 配置: ${DOCKER_COMPOSE_FILE}"

# 3.2 生成 spark-defaults.conf
SPARK_CONF_FILE="${ENV_DIR}/spark-defaults.conf"
SPARK_CONF_TEMPLATE="${WORKSPACE_DIR}/spark-defaults.conf.template"

# 检查 Spark 配置模板文件是否存在
if [ ! -f "${SPARK_CONF_TEMPLATE}" ]; then
    log_error "未找到 spark-defaults.conf 模板文件: ${SPARK_CONF_TEMPLATE}"
    exit 1
fi

# 生成 Spark 配置文件
envsubst < "${SPARK_CONF_TEMPLATE}" > "${SPARK_CONF_FILE}"
log_success "已生成 Spark 配置: ${SPARK_CONF_FILE}"

################################################################################
# 步骤 4: 清理旧环境（默认启用）
################################################################################

if [ "${CLEAN_OLD_ENV}" = true ]; then
    log_info "步骤 4/6: 清理旧的测试环境..."

    # 方法 1: 查找带有我们标签的容器
    log_info "查找由本脚本管理的 Iceberg 测试容器..."
    MANAGED_CONTAINERS=$(docker ps -a --filter "label=iceberg-dev-env.managed=true" --format "{{.Names}}" 2>/dev/null || true)

    # 方法 2: 查找匹配当前环境后缀的容器
    SUFFIX_CONTAINERS=$(docker ps -a --filter "name=-${ENV_SUFFIX}" --format "{{.Names}}" 2>/dev/null || true)

    # 合并两个列表并去重
    ALL_CONTAINERS_TO_CLEAN=$(echo "${MANAGED_CONTAINERS} ${SUFFIX_CONTAINERS}" | tr ' ' '\n' | sort -u | grep -v '^$' | tr '\n' ' ')

    if [ -n "${ALL_CONTAINERS_TO_CLEAN}" ]; then
        log_warning "发现以下容器需要清理:"
        echo "${ALL_CONTAINERS_TO_CLEAN}" | tr ' ' '\n' | sed 's/^/  - /'

        # 根据 AUTO_CONFIRM 决定是否需要用户确认
        if [ "${AUTO_CONFIRM}" = false ]; then
            echo ""
            log_warning "这些容器将被停止并删除。是否继续? (y/N)"
            read -r -p "> " CONFIRM

            if [[ ! $CONFIRM =~ ^[Yy]$ ]]; then
                log_error "用户取消操作"
                exit 1
            fi
        else
            echo ""
            log_info "自动清理模式已启用，将自动清理这些容器..."
        fi

        # 停止并删除容器
        log_info "正在清理容器..."
        for CONTAINER in ${ALL_CONTAINERS_TO_CLEAN}; do
            log_info "停止并删除容器: ${CONTAINER}"
            docker stop "${CONTAINER}" 2>/dev/null || true
            docker rm -f "${CONTAINER}" 2>/dev/null || true
        done

        # 尝试使用 docker-compose 清理相关资源（如果配置文件存在）
        if [ -f "${ENV_DIR}/docker-compose.yml" ]; then
            log_info "使用 docker-compose 清理网络和数据卷..."
            cd "${ENV_DIR}"
            ${DOCKER_COMPOSE_CMD} -f "${DOCKER_COMPOSE_FILE}" down -v 2>/dev/null || true
        fi

        # 清理可能残留的网络（只清理匹配的）
        log_info "清理残留网络..."
        docker network ls --filter "name=iceberg_net_${ENV_SUFFIX}" --format "{{.Name}}" 2>/dev/null | while read -r NETWORK; do
            if [ -n "${NETWORK}" ]; then
                docker network rm "${NETWORK}" 2>/dev/null || true
            fi
        done

        # 清理可能残留的数据卷（只清理匹配的）
        log_info "清理残留数据卷..."
        docker volume ls --filter "name=minio-data-${ENV_SUFFIX}" --format "{{.Name}}" 2>/dev/null | while read -r VOLUME; do
            if [ -n "${VOLUME}" ]; then
                docker volume rm "${VOLUME}" 2>/dev/null || true
            fi
        done

        log_success "旧环境已清理"
    else
        log_info "未发现需要清理的容器"
    fi
else
    log_info "步骤 4/6: 跳过清理旧环境（使用 --no-clean 参数）"
fi

################################################################################
# 步骤 5: 启动 Docker 容器
################################################################################

log_info "步骤 5/6: 启动 Docker 容器..."

cd "${ENV_DIR}"

# 创建必要的目录（在环境目录下）
mkdir -p "warehouse"
mkdir -p "notebooks"

if ${DOCKER_COMPOSE_CMD} -f "${DOCKER_COMPOSE_FILE}" up -d; then
    log_success "Docker 容器启动成功"
else
    log_error "Docker 容器启动失败"
    exit 1
fi

################################################################################
# 步骤 6: 等待服务就绪
################################################################################

log_info "步骤 6/6: 等待服务就绪..."

# 等待 Spark 容器启动
SPARK_CONTAINER="spark-iceberg-${ENV_SUFFIX}"
log_info "等待容器 ${SPARK_CONTAINER} 启动..."

MAX_WAIT=60
WAIT_COUNT=0
while [ $WAIT_COUNT -lt $MAX_WAIT ]; do
    if docker ps --filter "name=${SPARK_CONTAINER}" --filter "status=running" | grep -q "${SPARK_CONTAINER}"; then
        log_success "容器 ${SPARK_CONTAINER} 已启动"
        break
    fi
    sleep 2
    WAIT_COUNT=$((WAIT_COUNT + 2))
done

if [ $WAIT_COUNT -ge $MAX_WAIT ]; then
    log_error "等待容器启动超时"
    exit 1
fi

# 额外等待服务完全就绪
log_info "等待 Spark 服务完全就绪..."
sleep 10

################################################################################
# 完成
################################################################################

print_separator
log_success "部署完成！"
print_separator

echo ""
log_info "环境信息:"
echo "  环境名称:             ${ENV_SUFFIX}"
echo "  Spark 容器名:         spark-iceberg-${ENV_SUFFIX}"
echo "  环境目录:             ${ENV_DIR}"
echo "  配置文件:             ${DOCKER_COMPOSE_FILE}"
echo ""

log_info "访问地址:"
echo "  Jupyter:              http://localhost:${JUPYTER_PORT}"
echo "  Spark Master UI:      http://localhost:${SPARK_UI_PORT}"
echo "  Spark Driver UI:      http://localhost:${SPARK_DRIVER_UI_PORT_START}-${SPARK_DRIVER_UI_PORT_END}"
echo "                        - 4040: Thrift Server (自动启动)"
echo "                        - 4041: spark-sql (手动启动后可用)"
echo "                        - 4042: 其他 Spark 应用"
echo "  MinIO Console:        http://localhost:${MINIO_CONSOLE_PORT}"
echo "  REST Catalog:         http://localhost:${REST_PORT}"
echo ""

log_info "常用命令:"
echo "  # 进入 Spark SQL (Driver UI 将会在 4041 端口)"
echo "  docker exec -it spark-iceberg-${ENV_SUFFIX} spark-sql"
echo ""
echo "  # 查看 Thrift Server UI (自动启动)"
echo "  http://localhost:${SPARK_DRIVER_UI_PORT_START}"
echo ""
echo "  # 查看 spark-sql UI (运行 spark-sql 后)"
echo "  http://localhost:$((SPARK_DRIVER_UI_PORT_START + 1))"
echo ""
echo "  # 查看容器日志"
echo "  docker logs -f spark-iceberg-${ENV_SUFFIX}"
echo ""
echo "  # 停止环境"
echo "  cd ${ENV_DIR} && ${DOCKER_COMPOSE_CMD} -f docker-compose.yml down"
echo ""
echo "  # 完全清理环境（包括数据卷）"
echo "  cd ${ENV_DIR} && ${DOCKER_COMPOSE_CMD} -f docker-compose.yml down -v"
echo ""
echo "  # 删除环境目录"
echo "  rm -rf ${ENV_DIR}"
echo ""

print_separator
log_info "测试建议:"
echo "  1. 首先验证 Iceberg JAR 版本:"
echo "     docker exec -it spark-iceberg-${ENV_SUFFIX} ls -lh /opt/spark/jars/iceberg-spark-runtime-3.5_2.12-1.8.1.jar"
echo ""
echo "  2. 运行简单的 Spark SQL 测试:"
echo "     docker exec -it spark-iceberg-${ENV_SUFFIX} spark-sql"
echo "     > SHOW DATABASES;"
echo ""
echo "  3. 创建测试表并验证功能"
print_separator

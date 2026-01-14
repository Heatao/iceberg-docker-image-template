# Iceberg 本地开发环境自动化工具

> 一键部署 Iceberg + Spark 本地开发环境,支持多环境并行测试

## 快速开始

### 前置条件

- Docker & Docker Compose
- Iceberg 源码 (如需编译)

### 5 分钟上手

```bash
# 1. 克隆或进入项目目录
cd image-template

# 2. 部署环境
./iceberg-dev-deploy.sh -e my-test

# 3. 进入 Spark SQL
docker exec -it spark-iceberg-my-test spark-sql

# 4. 测试
spark-sql> CREATE TABLE demo.test (id INT, name STRING) USING iceberg;
spark-sql> INSERT INTO demo.test VALUES (1, 'Alice');
spark-sql> SELECT * FROM demo.test;
```

---

## 核心功能

### 1. 自动化部署 (`iceberg-dev-deploy.sh`)

一键完成编译、配置、部署全流程。

#### 基本用法

```bash
# 使用默认配置
./iceberg-dev-deploy.sh -e myenv

# 跳过编译 (JAR 已存在)
./iceberg-dev-deploy.sh -e myenv --skip-build

# 跳过编译并指定自定义 JAR 路径
./iceberg-dev-deploy.sh -e myenv --skip-build --jar-path /path/to/iceberg-spark-runtime.jar

# 自定义端口
./iceberg-dev-deploy.sh -e myenv -p 9000

# 交互式确认清理
./iceberg-dev-deploy.sh -e myenv --interactive
```

#### 常用参数

| 参数 | 说明 | 默认值 |
|------|------|--------|
| `-e, --env-suffix` | 环境后缀 | test-YYYYMMDD-HHMMSS |
| `-s, --iceberg-source` | Iceberg 源码目录 | 见脚本配置 |
| `-w, --workspace` | 工作目录 | 当前目录 |
| `--skip-build` | 跳过编译 | false |
| `--jar-path` | 指定 JAR 包路径（需配合 --skip-build 使用） | 使用默认路径 |
| `--no-clean` | 不清理旧环境 | false (默认清理) |
| `--interactive` | 清理前需要确认 | false (默认自动) |
| `-p, --port-base` | 起始端口号 | 8888 |
| `-h, --help` | 显示帮助 | - |

#### 执行流程

1. **编译 Iceberg** (可选) - 使用 Gradle 编译 Spark Runtime JAR
2. **创建环境目录** - `envs/{ENV_SUFFIX}/`
3. **生成配置文件** - docker-compose.yml & spark-defaults.conf
4. **清理旧环境** - 自动清理同名容器 (可选)
5. **启动服务** - Spark, REST Catalog, MinIO
6. **等待就绪** - 验证服务状态

### 2. 环境管理 (`iceberg-env-manager.sh`)

管理和清理测试环境。

#### 基本用法

```bash
# 列出所有环境
./iceberg-env-manager.sh list

# 查看环境详情
./iceberg-env-manager.sh info myenv

# 清理指定环境
./iceberg-env-manager.sh clean myenv

# 清理所有已停止的环境
./iceberg-env-manager.sh clean-all

# 清理 Docker 资源
./iceberg-env-manager.sh prune
```

#### 环境结构

```
image-template/
└── envs/
    └── myenv/
        ├── docker-compose.yml          # Docker Compose 配置
        ├── spark-defaults.conf         # Spark 配置
        ├── iceberg-spark-runtime-*.jar # Iceberg JAR
        ├── warehouse/                  # 数据仓库
        └── notebooks/                  # Jupyter notebooks
```

---

## 设计思路

### 核心原则

1. **多环境隔离** - 每个环境独立,互不干扰
2. **自动化优先** - 最小化手动操作
3. **安全可靠** - 精准清理,不误删容器
4. **配置可追溯** - 所有配置文件版本化

### 技术方案

#### 1. 动态命名

所有资源使用环境后缀:
- 容器: `spark-iceberg-{ENV_SUFFIX}`
- 网络: `iceberg_net_{ENV_SUFFIX}`
- 数据卷: `minio-data-{ENV_SUFFIX}`

#### 2. 标签管理

使用 Docker Labels 识别容器:
```yaml
labels:
  - "iceberg-dev-env=true"
  - "iceberg-dev-env.managed=true"
  - "iceberg-dev-env.suffix=${ENV_SUFFIX}"
```

查询由脚本管理的容器:
```bash
docker ps -a --filter "label=iceberg-dev-env.managed=true"
```

#### 3. 配置模板化

使用模板 + `envsubst` 动态生成配置:

**docker-compose.template.yml**:
```yaml
services:
  spark-iceberg-${ENV_SUFFIX}:
    container_name: spark-iceberg-${ENV_SUFFIX}
```

**spark-defaults.conf.template**:
```properties
spark.sql.catalog.demo.uri  http://iceberg-rest-${ENV_SUFFIX}:8181
```

#### 4. 服务名称解析

确保所有服务使用正确的主机名:
- Spark → REST: `iceberg-rest-${ENV_SUFFIX}`
- Spark → MinIO: `minio-${ENV_SUFFIX}`
- REST → MinIO: `minio-${ENV_SUFFIX}`
- MinIO 虚拟主机: `warehouse.minio-${ENV_SUFFIX}`

---

## 常见问题

### Q1: 端口被占用怎么办?

**现象**: `port is already allocated`

**解决**:
```bash
# 方案 1: 脚本会自动清理旧容器
./iceberg-dev-deploy.sh -e myenv

# 方案 2: 使用不同端口
./iceberg-dev-deploy.sh -e myenv -p 9000
```

### Q2: 容器无法启动?

**排查步骤**:

```bash
# 1. 查看容器状态
docker ps -a | grep myenv

# 2. 查看日志
docker logs spark-iceberg-myenv
docker logs iceberg-rest-myenv
docker logs minio-myenv

# 3. 检查网络
docker network inspect iceberg_net_myenv

# 4. 验证配置
cat envs/myenv/docker-compose.yml
cat envs/myenv/spark-defaults.conf
```

### Q3: 创建表失败 - DNS 解析错误?

**现象**: `UnknownHostException: warehouse.minio-xxx`

**原因**: 旧环境使用了错误的配置

**解决**:
```bash
# 完全清理并重新部署
./iceberg-env-manager.sh clean myenv
./iceberg-dev-deploy.sh -e myenv
```

### Q4: JAR 文件未找到?

**现象**: `未找到 JAR 文件`

**解决**:
```bash
# 方案 1: 手动编译
cd /path/to/iceberg
./gradlew :iceberg-spark:iceberg-spark-runtime-3.5_2.12:assemble -x test

# 方案 2: 让脚本自动编译 (移除 --skip-build)
./iceberg-dev-deploy.sh -e myenv

# 方案 3: 跳过编译并指定自定义 JAR 路径
./iceberg-dev-deploy.sh -e myenv --skip-build --jar-path /absolute/path/to/your-jar.jar
```

### Q5: 如何并行测试多个版本?

```bash
# 环境 A (默认端口)
./iceberg-dev-deploy.sh -e version-a

# 环境 B (不同端口)
./iceberg-dev-deploy.sh -e version-b -p 9000

# 环境 C (不同端口)
./iceberg-dev-deploy.sh -e version-c -p 10000

# 同时访问三个环境
docker exec -it spark-iceberg-version-a spark-sql
docker exec -it spark-iceberg-version-b spark-sql
docker exec -it spark-iceberg-version-c spark-sql
```

### Q6: 如何保留测试数据?

**停止但不删除**:
```bash
cd envs/myenv
docker-compose stop
```

**重新启动** (数据仍在):
```bash
cd envs/myenv
docker-compose up -d
```

### Q7: 如何清理所有旧环境?

```bash
# 方案 1: 使用管理脚本
./iceberg-env-manager.sh clean-all

# 方案 2: 手动清理
docker ps -a --filter "label=iceberg-dev-env.managed=true" -q | xargs docker rm -f
docker volume prune -f
docker network prune -f
```

---

## 故障排查

### 诊断清单

当遇到问题时,按以下顺序检查:

- [ ] Docker 服务是否运行: `docker ps`
- [ ] 容器是否启动: `docker ps -a | grep myenv`
- [ ] 查看容器日志: `docker logs <container-name>`
- [ ] 检查网络连通性: `docker exec <container> curl http://...`
- [ ] 验证配置文件: `cat envs/myenv/*.{yml,conf}`
- [ ] 检查端口占用: `lsof -i :8888`
- [ ] 查看磁盘空间: `df -h`

### 日志收集

```bash
# 收集所有日志
ENV=myenv
mkdir -p logs-${ENV}

docker logs spark-iceberg-${ENV} > logs-${ENV}/spark.log 2>&1
docker logs iceberg-rest-${ENV} > logs-${ENV}/rest.log 2>&1
docker logs minio-${ENV} > logs-${ENV}/minio.log 2>&1
docker logs mc-${ENV} > logs-${ENV}/mc.log 2>&1

# 收集配置
cp envs/${ENV}/docker-compose.yml logs-${ENV}/
cp envs/${ENV}/spark-defaults.conf logs-${ENV}/

# 打包
tar -czf logs-${ENV}.tar.gz logs-${ENV}/
```

### 完全重置

```bash
# 1. 停止所有测试容器
docker ps -a --filter "label=iceberg-dev-env.managed=true" -q | xargs docker stop

# 2. 删除所有测试容器
docker ps -a --filter "label=iceberg-dev-env.managed=true" -q | xargs docker rm -f

# 3. 清理网络和数据卷
docker network prune -f
docker volume prune -f

# 4. 清理环境目录
rm -rf envs/*

# 5. 重新部署
./iceberg-dev-deploy.sh -e fresh-start
```

---

## 高级用法

### 自定义 Spark 配置

编辑模板文件添加配置:
```bash
vim spark-defaults.conf.template
```

添加自定义参数:
```properties
spark.driver.memory                    4g
spark.executor.memory                  4g
spark.sql.shuffle.partitions           200
```

重新部署生效:
```bash
./iceberg-dev-deploy.sh -e myenv
```

### 挂载本地数据

修改生成的 `envs/myenv/docker-compose.yml`:
```yaml
services:
  spark-iceberg-myenv:
    volumes:
      - /path/to/local/data:/data
```

重启容器:
```bash
cd envs/myenv
docker-compose restart
```

### 集成到 CI/CD

```bash
#!/bin/bash
# ci-test.sh

ENV="ci-${BUILD_ID}"

# 部署
./iceberg-dev-deploy.sh -e ${ENV} -p 20000

# 运行测试
docker exec spark-iceberg-${ENV} spark-submit \
  --class com.example.Test /path/to/test.jar

# 清理
./iceberg-env-manager.sh clean ${ENV}
```

---

## 项目结构

```
image-template/
├── docker-compose.template.yml    # Docker Compose 模板
├── spark-defaults.conf.template   # Spark 配置模板
├── iceberg-dev-deploy.sh          # 部署脚本
├── iceberg-env-manager.sh         # 环境管理脚本
├── .gitignore                     # Git 忽略规则
├── README.md                      # 本文档
└── envs/                          # 环境目录 (git ignored)
    ├── env-1/
    ├── env-2/
    └── ...
```

---

## 贡献指南

欢迎提交 Issue 和 Pull Request!

### 开发建议

1. 修改模板文件后测试生成结果
2. 添加详细的注释
3. 更新文档
4. 运行测试脚本验证

### 测试

```bash
# 运行测试
./test.sh

# 应该看到所有测试通过
[PASS] 部署脚本存在且可执行
[PASS] 管理脚本存在且可执行
...
所有测试通过!
```

---

## 许可证

MIT License

---

## 更新日志

### v2.0 (2026-01-12)

**新增**:
- Docker Labels 精准识别容器
- 动态生成 Spark 配置
- MinIO 虚拟主机风格支持
- 独立环境目录结构
- 环境管理脚本

**修复**:
- 端口冲突自动清理
- DNS 解析问题
- 配置文件路径问题

**改进**:
- 默认自动清理旧环境
- 更详细的日志输出
- 完善的错误处理

---

## 联系方式

如有问题或建议,请提交 Issue。

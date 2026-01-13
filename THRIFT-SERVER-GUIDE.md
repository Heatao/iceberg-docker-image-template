# Spark Thrift Server 使用指南

## 什么是 Spark Thrift Server？

Spark Thrift Server 是一个 **JDBC/ODBC 服务器**，对应 Hive 的 HiveServer2 实现。它允许通过标准的数据库接口（JDBC/ODBC）来访问 Spark SQL，无需编写任何 Spark 代码。

### 主要特点

1. **标准 SQL 接口**: 使用标准 JDBC/ODBC 协议
2. **多用户并发**: 支持多个客户端同时连接
3. **无需编程**: BI 工具和数据分析师可直接使用 SQL
4. **共享上下文**: 所有连接共享同一个 SparkContext

### 与 spark-sql 的区别

| 特性 | Thrift Server | spark-sql |
|------|--------------|-----------|
| **启动方式** | 容器自动启动 | 手动启动交互式 CLI |
| **连接方式** | JDBC/ODBC (端口 10000) | 本地终端 |
| **使用场景** | BI 工具、远程客户端 | 本地测试、脚本执行 |
| **并发支持** | ✅ 多客户端并发 | ❌ 单用户交互 |
| **持久运行** | ✅ 后台持续运行 | ❌ 交互式会话 |
| **Driver UI 端口** | 4040 | 4041 |

---

## 在我们的环境中使用 Thrift Server

### 1. 自动启动

容器启动时会自动运行 Thrift Server：

```bash
# 查看 Thrift Server 进程
docker exec spark-iceberg-my-first-test2 jps

# 输出应包含:
# 227 SparkSubmit  <- Thrift Server (org.apache.spark.sql.hive.thriftserver.HiveThriftServer2)
```

### 2. 访问 Web UI

**Thrift Server Driver UI**: http://localhost:4040

可以看到：
- 当前正在执行的 SQL 查询
- 查询历史记录
- 执行计划和性能指标
- Executor 信息

### 3. 连接方式

#### 方式 1: 容器内使用 beeline (测试用)

```bash
# 进入容器
docker exec -it spark-iceberg-my-first-test2 bash

# 连接 Thrift Server
beeline -u "jdbc:hive2://localhost:10000"

# 或者直接执行 SQL
beeline -u "jdbc:hive2://localhost:10000" -e "SHOW NAMESPACES IN demo;"
```

#### 方式 2: 宿主机使用 beeline

```bash
# 从容器复制 JDBC 驱动到宿主机
docker cp spark-iceberg-my-first-test2:/opt/spark/jars/hive-jdbc-2.3.9.jar ./

# 使用 beeline (需要安装)
beeline -u "jdbc:hive2://localhost:10000"
```

#### 方式 3: Python 程序连接

```python
from pyhive import hive

# 连接 Thrift Server
conn = hive.Connection(
    host='localhost',
    port=10000,
    database='demo'
)

cursor = conn.cursor()
cursor.execute('SELECT * FROM demo.taxi_trips LIMIT 10')

for row in cursor.fetchall():
    print(row)

cursor.close()
conn.close()
```

安装依赖：
```bash
pip install pyhive thrift sasl thrift_sasl
```

#### 方式 4: DBeaver / DataGrip 等 SQL 工具

**连接配置**：
- **Driver**: Apache Hive
- **Host**: localhost
- **Port**: 10000
- **Database**: demo
- **Username**: (留空或任意)
- **Password**: (留空)
- **JDBC URL**: `jdbc:hive2://localhost:10000/demo`

**JDBC Driver JAR**:
```bash
# 从容器复制驱动
docker cp spark-iceberg-my-first-test2:/opt/spark/jars/hive-jdbc-2.3.9.jar ~/Downloads/

# 在 DBeaver 中:
# 1. Database -> Driver Manager -> New
# 2. Driver Name: Spark Thrift Server
# 3. Class Name: org.apache.hive.jdbc.HiveDriver
# 4. 添加 JAR: hive-jdbc-2.3.9.jar
```

#### 方式 5: BI 工具 (Tableau, Power BI, Metabase)

大多数 BI 工具都支持 Hive/Spark 连接器。

**Tableau**:
- Connector: Apache Spark SQL
- Server: localhost
- Port: 10000
- Type: SparkThriftServer
- Authentication: Username (任意)

**Metabase**:
- Database type: Spark SQL
- Host: localhost
- Port: 10000
- Database name: demo

---

## 常用 SQL 操作

### 1. 基础查询

```bash
beeline -u "jdbc:hive2://localhost:10000" << EOF
-- 查看所有 catalog
SHOW CATALOGS;

-- 查看 demo catalog 中的 namespace
SHOW NAMESPACES IN demo;

-- 使用 demo catalog
USE demo;

-- 创建 namespace
CREATE NAMESPACE IF NOT EXISTS demo.test_db;

-- 查看所有表
SHOW TABLES IN demo.nyc;

-- 查询数据
SELECT * FROM demo.nyc.taxis LIMIT 10;
EOF
```

### 2. 创建 Iceberg 表

```sql
-- 创建表
CREATE TABLE demo.test_db.users (
    id BIGINT,
    name STRING,
    email STRING,
    created_at TIMESTAMP
) USING iceberg;

-- 插入数据
INSERT INTO demo.test_db.users VALUES
(1, 'Alice', 'alice@example.com', current_timestamp()),
(2, 'Bob', 'bob@example.com', current_timestamp());

-- 查询
SELECT * FROM demo.test_db.users;
```

### 3. 使用 Iceberg 时间旅行

```sql
-- 查看表历史
SELECT * FROM demo.test_db.users.history;

-- 查看快照
SELECT * FROM demo.test_db.users.snapshots;

-- 时间旅行查询
SELECT * FROM demo.test_db.users
TIMESTAMP AS OF '2026-01-13 10:00:00';

-- 回滚到指定快照
CALL demo.system.rollback_to_snapshot('test_db.users', 1234567890);
```

---

## 实战示例

### 示例 1: 分析 NYC Taxi 数据

```bash
# 使用 beeline 交互式分析
docker exec -it spark-iceberg-my-first-test2 beeline -u "jdbc:hive2://localhost:10000"
```

```sql
-- 切换到 demo catalog
USE demo;

-- 查看可用的表
SHOW TABLES IN nyc;

-- 分析出租车数据
SELECT
    vendor_id,
    COUNT(*) as trip_count,
    AVG(trip_distance) as avg_distance,
    AVG(total_amount) as avg_fare
FROM demo.nyc.taxis
GROUP BY vendor_id;

-- 按小时统计行程
SELECT
    HOUR(tpep_pickup_datetime) as hour,
    COUNT(*) as trips
FROM demo.nyc.taxis
GROUP BY HOUR(tpep_pickup_datetime)
ORDER BY hour;
```

### 示例 2: Python 脚本定时查询

```python
#!/usr/bin/env python3
"""
定时查询 Iceberg 表并生成报表
"""

from pyhive import hive
import pandas as pd
from datetime import datetime

def generate_daily_report():
    # 连接 Thrift Server
    conn = hive.Connection(
        host='localhost',
        port=10000,
        database='demo'
    )

    # 执行查询
    query = """
    SELECT
        DATE(tpep_pickup_datetime) as trip_date,
        COUNT(*) as total_trips,
        SUM(total_amount) as total_revenue,
        AVG(trip_distance) as avg_distance
    FROM demo.nyc.taxis
    WHERE DATE(tpep_pickup_datetime) >= DATE_SUB(CURRENT_DATE(), 7)
    GROUP BY DATE(tpep_pickup_datetime)
    ORDER BY trip_date DESC
    """

    # 转换为 DataFrame
    df = pd.read_sql(query, conn)

    # 保存报表
    report_file = f"taxi_report_{datetime.now().strftime('%Y%m%d')}.csv"
    df.to_csv(report_file, index=False)
    print(f"Report saved to {report_file}")

    conn.close()

if __name__ == '__main__':
    generate_daily_report()
```

运行：
```bash
# 安装依赖
pip install pyhive pandas sqlalchemy

# 执行脚本
python3 generate_report.py
```

### 示例 3: 与 Jupyter Notebook 集成

```python
# 在 Jupyter Notebook 中
from pyhive import hive
import pandas as pd
import matplotlib.pyplot as plt

# 连接
conn = hive.Connection(host='localhost', port=10000, database='demo')

# 查询数据
query = "SELECT vendor_id, COUNT(*) as cnt FROM demo.nyc.taxis GROUP BY vendor_id"
df = pd.read_sql(query, conn)

# 可视化
df.plot(kind='bar', x='vendor_id', y='cnt', title='Trips by Vendor')
plt.show()

conn.close()
```

---

## 性能优化

### 1. 连接池配置

对于高并发场景，使用连接池：

```python
from sqlalchemy import create_engine, pool

engine = create_engine(
    'hive://localhost:10000/demo',
    poolclass=pool.QueuePool,
    pool_size=10,
    max_overflow=20
)

# 使用连接池
with engine.connect() as conn:
    result = conn.execute("SELECT * FROM demo.nyc.taxis LIMIT 10")
    for row in result:
        print(row)
```

### 2. Thrift Server 配置优化

修改 `spark-defaults.conf.template`：

```properties
# Thrift Server 线程池大小
spark.sql.thriftServer.incrementalCollect  true
spark.sql.thriftServer.ui.retainedSessions 200
spark.sql.thriftServer.ui.retainedStatements 200

# 内存配置
spark.driver.memory                        4g
spark.executor.memory                      4g

# 并发查询数
spark.sql.thriftserver.scheduler.pool      fair
spark.scheduler.mode                       FAIR
```

---

## 故障排查

### 问题 1: 连接被拒绝

```bash
# 检查 Thrift Server 是否运行
docker exec spark-iceberg-my-first-test2 jps | grep SparkSubmit

# 检查端口监听
docker exec spark-iceberg-my-first-test2 netstat -tln | grep 10000

# 查看日志
docker logs spark-iceberg-my-first-test2 | grep -i thrift
```

### 问题 2: Catalog 不存在

```sql
-- 错误: [SCHEMA_NOT_FOUND] The schema `demo`.`default` cannot be found

-- 解决: 创建默认 namespace
CREATE NAMESPACE IF NOT EXISTS demo.default;
```

### 问题 3: 查询超时

```python
# 设置超时时间
conn = hive.Connection(
    host='localhost',
    port=10000,
    database='demo',
    configuration={'hive.server2.thrift.client.connect.timeout': '60000'}
)
```

### 问题 4: JDBC 驱动问题

```bash
# 确保使用正确的 JDBC URL 格式
jdbc:hive2://localhost:10000/demo

# 不要使用 jdbc:spark://...
# 不要使用 jdbc:hive://... (Hive 1.x 格式)
```

---

## 端口说明

| 端口 | 服务 | 协议 | 说明 |
|------|------|------|------|
| 10000 | Thrift Server | Binary | JDBC/ODBC 连接 (默认) |
| 10001 | Thrift Server | HTTP | HTTP 传输模式 (可选) |
| 4040 | Driver UI | HTTP | Thrift Server Web UI |
| 8080 | Master UI | HTTP | Spark 集群管理 UI |

---

## 安全建议

对于生产环境，建议：

1. **启用认证**:
```properties
spark.sql.hive.thriftServer.singleSession  false
hive.server2.authentication                KERBEROS
```

2. **使用 SSL**:
```properties
hive.server2.use.SSL                       true
hive.server2.keystore.path                 /path/to/keystore
hive.server2.keystore.password             password
```

3. **限制访问**:
```bash
# 只允许容器内部访问
# 修改 docker-compose.yml，移除 10000 端口映射
# ports:
#   - "10000:10000"  # 删除这行
```

---

## 最佳实践

### 1. 使用 Thrift Server 的场景

✅ **推荐使用**:
- BI 工具连接 (Tableau, Power BI, Metabase)
- 多用户并发查询
- Python/Java 程序定时任务
- 数据分析师使用 SQL 工具
- 需要持久化 Spark 上下文

❌ **不推荐使用**:
- 本地快速测试 (用 spark-sql 更快)
- 复杂的 Spark 程序 (用 spark-submit)
- 需要完全控制 SparkSession

### 2. 监控和调优

```bash
# 实时监控查询
watch -n 5 'curl -s http://localhost:4040/api/v1/applications | jq .'

# 查看活跃查询
curl http://localhost:4040/api/v1/applications/[app-id]/sql

# 查看执行计划
# 在 UI 中: http://localhost:4040 -> SQL -> 点击查询
```

---

## 参考资料

- [Apache Spark Thrift Server 官方文档](https://spark.apache.org/docs/latest/sql-distributed-sql-engine.html)
- [Hive JDBC Driver 文档](https://cwiki.apache.org/confluence/display/Hive/HiveServer2+Clients#HiveServer2Clients-JDBC)
- [tabulario/docker-spark-iceberg GitHub](https://github.com/tabular-io/docker-spark-iceberg)
- [Apache Iceberg 文档](https://iceberg.apache.org/docs/latest/)

---

## 总结

Spark Thrift Server 提供了一个强大的 JDBC/ODBC 接口，让你可以：

1. 使用任何支持 JDBC 的工具连接 Spark
2. 让数据分析师直接使用 SQL，无需学习 Spark API
3. 集成 BI 工具进行数据可视化
4. 编写 Python/Java 程序定时查询 Iceberg 表
5. 支持多用户并发访问

在我们的环境中，Thrift Server 自动启动在 **端口 10000**，你可以通过 beeline、Python、BI 工具等多种方式连接使用。

Happy querying! 🚀

#!/bin/bash
# 重启整个大数据集群（不做格式化/元数据初始化等一次性操作，数据不受影响）
# 用法：docker exec -it linux001 bash 后执行 /restart-bigdata.sh

echo "========== 停止阶段 =========="

# 1. 停 HiveServer2 / Metastore（nohup 方式启动的，用 pkill）
pkill -f "hive --service hiveserver2" 2>/dev/null
pkill -f "hive --service metastore" 2>/dev/null

# 2. 停 Spark Standalone 与 HistoryServer
/usr/bigdata/spark-4.2.0-bin-hadoop3/sbin/stop-history-server.sh 2>/dev/null
/usr/bigdata/spark-4.2.0-bin-hadoop3/sbin/stop-all.sh 2>/dev/null

# 3. 停 YARN / TimelineServer / JobHistory
/usr/bigdata/hadoop-3.5.0/sbin/mr-jobhistory-daemon.sh stop historyserver 2>/dev/null
/usr/bigdata/hadoop-3.5.0/sbin/yarn-daemon.sh stop timelineserver 2>/dev/null
/usr/bigdata/hadoop-3.5.0/sbin/stop-yarn.sh 2>/dev/null

# 4. 停 HDFS
/usr/bigdata/hadoop-3.5.0/sbin/stop-dfs.sh 2>/dev/null

# 5. 等待端口/进程释放
sleep 10

echo "========== 启动阶段 =========="

# 6. 启动 HDFS
/usr/bigdata/hadoop-3.5.0/sbin/start-dfs.sh

# NameNode 重启后若处于安全模式则解除
hadoop dfsadmin -safemode leave 2>/dev/null

# 7. 启动 YARN / TimelineServer / JobHistory
/usr/bigdata/hadoop-3.5.0/sbin/start-yarn.sh
/usr/bigdata/hadoop-3.5.0/sbin/yarn-daemon.sh start timelineserver
/usr/bigdata/hadoop-3.5.0/sbin/mr-jobhistory-daemon.sh start historyserver

# 8. 启动 Spark Standalone 与 HistoryServer
/usr/bigdata/spark-4.2.0-bin-hadoop3/sbin/start-all.sh
/usr/bigdata/spark-4.2.0-bin-hadoop3/sbin/start-history-server.sh

# 9. 启动 HiveServer2（Hive 4 默认引擎为 tez，这里显式使用 mr）
nohup hive --service hiveserver2 -hiveconf hive.execution.engine=mr > /usr/bigdata/apache-hive-4.2.1-bin/logs/hiveserver2.log 2>&1 &

echo "========== 集群进程（jps）=========="
sleep 5
jps
echo "restart-bigdata.sh 执行完成"

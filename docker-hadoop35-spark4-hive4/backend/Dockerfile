FROM eclipse-temurin:21-jdk
WORKDIR /app
COPY backend/bigdata-dev-backend-v2-2.0.jar app.jar


ADD bigdata-ubuntu/spark-4.2.0-bin-hadoop3.gz /usr/bigdata/
ADD bigdata-ubuntu/apache-hive-4.2.1-bin.tar.gz /usr/bigdata/
ADD bigdata-ubuntu/hadoop-3.5.0-aarch64.tar.gz /usr/bigdata/

ADD bigdata-ubuntu/openjdk-21.0.2_linux-aarch64_bin.tar.gz /usr/bigdata/

# JDK 解压目录名因发行版而异，统一软链为 jdk21
RUN JDK_DIR=$(find /usr/bigdata -maxdepth 1 -type d -name '*jdk*21*' | head -n 1) && \
    test -n "$JDK_DIR" && ln -snf "$JDK_DIR" /usr/bigdata/jdk21

# 设置环境变量与系统时区
ENV TZ=Asia/Shanghai
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

## 各种配置文件
ADD bigdata-ubuntu/hadoop-env.sh /usr/bigdata/hadoop-3.5.0/etc/hadoop/
ADD bigdata-ubuntu/core-site.xml /usr/bigdata/hadoop-3.5.0/etc/hadoop/
ADD bigdata-ubuntu/hdfs-site.xml /usr/bigdata/hadoop-3.5.0/etc/hadoop/
ADD bigdata-ubuntu/workers /usr/bigdata/hadoop-3.5.0/etc/hadoop/
ADD bigdata-ubuntu/yarn-site.xml /usr/bigdata/hadoop-3.5.0/etc/hadoop/
ADD bigdata-ubuntu/spark_workers /usr/bigdata/spark-4.2.0-bin-hadoop3/conf/workers
ADD bigdata-ubuntu/spark-env.sh /usr/bigdata/spark-4.2.0-bin-hadoop3/conf/
ADD bigdata-ubuntu/spark-defaults.conf /usr/bigdata/spark-4.2.0-bin-hadoop3/conf/
ADD bigdata-ubuntu/hive-site.xml /usr/bigdata/apache-hive-4.2.1-bin/conf/
ADD bigdata-ubuntu/hive-log4j2.properties /usr/bigdata/apache-hive-4.2.1-bin/conf/
ADD bigdata-ubuntu/hive-env.sh /usr/bigdata/apache-hive-4.2.1-bin/conf/

# MySQL 驱动
ADD bigdata-ubuntu/mysql-connector-j-8.0.31.jar /usr/bigdata/apache-hive-4.2.1-bin/lib/mysql-connector-java.jar
ADD bigdata-ubuntu/mysql-connector-j-8.0.31.jar /usr/bigdata/spark-4.2.0-bin-hadoop3/jars/mysql-connector-java.jar

# Guava 版本统一
RUN rm -f /usr/bigdata/apache-hive-4.2.1-bin/lib/guava-*.jar && \
    cp /usr/bigdata/hadoop-3.5.0/share/hadoop/common/lib/guava-*.jar /usr/bigdata/apache-hive-4.2.1-bin/lib/

# Spark 的 Hive 客户端（spark.sql.hive.metastore.jars=path）会隔离加载 Hive lib/* 下所有 jar，
# Hive 发行包不含 Hadoop jar，缺少 hadoop-hdfs-* 会导致 metastore 客户端初始化失败，从 Hadoop 目录补入
RUN cp /usr/bigdata/hadoop-3.5.0/share/hadoop/hdfs/hadoop-hdfs-*.jar /usr/bigdata/apache-hive-4.2.1-bin/lib/

## 设置环境变量
ENV JAVA_HOME=/usr/bigdata/jdk21
ENV HADOOP_HOME=/usr/bigdata/hadoop-3.5.0
ENV PATH=$PATH:$HADOOP_HOME/bin

ENV HIVE_HOME=/usr/bigdata/apache-hive-4.2.1-bin
ENV PATH=$PATH:$HIVE_HOME/bin
ENV HADOOP_CONF_DIR="/usr/bigdata/hadoop-3.5.0/etc/hadoop/"
ENV YARN_CONF_DIR="/usr/bigdata/hadoop-3.5.0/etc/hadoop/"

RUN chmod -R +x /usr/bigdata/hadoop-3.5.0/

EXPOSE 8080
ENTRYPOINT ["java","-Duser.timezone=Asia/Shanghai", "-jar", "app.jar"]

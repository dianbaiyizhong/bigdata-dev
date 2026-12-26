# monitor-minio

纯监控栈：Prometheus + Grafana 监控 MinIO 流量（含容器级网络流量）。

**被监控的 MinIO 不在本工程里**：它是 hadoop 集群网络（`172.18.0.0/16`）中的
`minio-server` 容器，固定 IP `172.18.0.20`，由
`../docker-hadoop35-spark4-hive4/docker-compose.minio.yml` 启动。
本工程只负责采集与展示，换 MinIO 地址不用动这里以外的任何东西。

> 说明：原方案的 cAdvisor 在 Docker Desktop for macOS/Windows 上**采集不到任何数据**
> （日志报 `failed to identify the read-write layer ID ... /rootfs/var/lib/docker/...`），
> 因此改用自建的 `exporter/`（docker-stats-exporter，走 Docker Engine API），
> 输出同样命名的 `container_network_*` 指标，仪表盘查询无需改动。
> cAdvisor 保留为 `linux` profile，在 Linux 宿主机上可用 `--profile linux` 启用。

## 看实时流量在哪看

打开 http://localhost:3000 → 仪表盘 **「MinIO 实时流量」**（每 5 秒刷新）：

**顶部四个大数字就是实时进出带宽（单位自动按 KB/s、MB/s 显示）：**

| 面板 | 含义 |
|------|------|
| ⬇ 实时下载（客户端读取） | MinIO 发出去的字节/S3 下载带宽 |
| ⬆ 实时上传（客户端写入） | MinIO 收到的字节/S3 上传带宽 |
| 容器网卡 出 TX | 容器 eth0 出方向总流量（含 S3 + 控制台 + 心跳） |
| 容器网卡 入 RX | 容器 eth0 入方向总流量 |

再往下是 **「实时带宽曲线（30 秒窗口）」**（4 条线：S3 下载/上传 + 网卡 TX/RX），
以及「今日累计上传/下载」。

> 「⬇ 下载」用的是 MinIO 的 `minio_s3_traffic_sent_bytes`（服务端视角的发送），
> 「⬆ 上传」用 `minio_s3_traffic_received_bytes`；网卡 TX/RX 是 `docker stats` 同源数据，
> 两者差值是 S3 协议开销 + 控制台/健康检查流量。

不想开 Grafana 的话，命令行直接看也可以：

```bash
docker stats --no-stream minio-server        # 实时累计 RX/TX
# 或查瞬时带宽（Prometheus 表达式）
curl -sG http://localhost:9090/api/v1/query \
  --data-urlencode 'query=sum(rate(minio_s3_traffic_sent_bytes{job="minio"}[30s]))'
```

## 运行状态

| 服务 | 地址 | 说明 |
|------|------|------|
| MinIO（外部） | http://localhost:9001 | 容器 `minio-server`，S3 API 在 9000，admin / adminadmin |
| Grafana | http://localhost:3000 | admin / admin，已自动导入「MinIO 实时流量」仪表盘 |
| Prometheus | http://localhost:9090 | 数据保留 15 天，抓 `172.18.0.20:9000` |
| docker-stats-exporter | http://localhost:9101/metrics | 容器网络收发 / CPU / 内存 |

## 启动

```bash
# 1) 先有 MinIO（在 hadoop 工程目录下，固定 IP 172.18.0.20）
cd ../docker-hadoop35-spark4-hive4
docker compose -f docker-compose.minio.yml up -d

# 2) 再起监控栈（首次会自动构建 exporter 镜像）
cd ../monitor-minio
docker compose up -d
```

**不需要手动建任何 docker 网络**：MinIO 用的 `docker-hadoop35-spark4-hive4_mynetwork`
由那套 compose 创建；本工程用自己的 `monitor-minio_default`。

改完 `prometheus/prometheus.yml` 后要 `docker compose restart prometheus`（配置是只读挂载，不会自动热加载）。

## 换成别的 MinIO 地址

只改 `prometheus/prometheus.yml` 里 `minio` 和 `minio-node` 两个 job 的 `targets`：

```yaml
    static_configs:
      - targets: ["172.18.0.20:9000"]   # 改成 内网IP:9000 / host.docker.internal:9000
```

然后 `docker compose restart prometheus`。Grafana 仪表盘不用动（查询按 job 名走）。

## MinIO 本体（`docker-compose.minio.yml`）

```bash
cd docker-hadoop35-spark4-hive4
docker compose -f docker-compose.minio.yml up -d      # 起
docker compose -f docker-compose.minio.yml down       # 停（不动数据）
docker logs -f minio-server                           # 看日志
```

要点：

1. **固定 IP `172.18.0.20`** 挂在 `mynetwork` 上，所以 `linux001/002/003`、`backend`
   可以直接用 `http://172.18.0.20:9000` 访问，`core-site.xml` 里的 `fs.s3a.endpoint` 就写这个。
2. **数据目录**由 `MINIO_DATA_DIR` 控制，默认本工程下的 `./minio-data`
   （从 `/Users/huanghaoming/Downloads/s3_data` 备份复制而来，历史数据都在）。
   换目录：`MINIO_DATA_DIR=/data/minio-data docker compose -f docker-compose.minio.yml up -d`。
3. **`MINIO_PROMETHEUS_AUTH_TYPE: public`** 是监控能用的前提，否则 `/minio/v2/metrics` 返回 403。
   不想公开暴露就改用 bearer token：`mc admin prometheus generate` 生成后，在
   `prometheus.yml` 的 minio job 里配 `authorization: {type: Bearer, credentials: <token>}`。
4. **镜像默认 `minio/minio:RELEASE.2025-04-22T22-12-26Z`**（多架构，Mac arm64 / Linux amd64 都能跑）。
   换版本用 `MINIO_IMAGE=alpine/minio:RELEASE.2025-10-15T17-29-55Z ... up -d`，
   注意 `alpine/minio` 只有 amd64（Mac 上会走模拟，慢）；它默认以 UID 100 运行，
   数据目录属主不是 100 会报 `file access denied`，所以 compose 里统一加了 `user: "0:0"`。
5. 这个版本删掉了 `minio_cluster_usage_total_bytes`（对象占用容量），所以仪表盘容量面板写成
   `sum(minio_cluster_usage_total_bytes) or (总容量 - 剩余容量)`，老版本用对象占用值、
   新版本自动退化为「磁盘已用」，两边都能出数。

### 数据目录说明

- 数据现放在 `docker-hadoop35-spark4-hive4/minio-data/`（工程内，随项目走，
  `/Volumes/MyDisk` 移动硬盘方案已弃用）。
- `/Users/huanghaoming/Downloads/s3_data` 保留作备份来源，运行数据以工程内目录为准。
- 备份/迁移用 `ditto`（macOS 自带 rsync 是 openrsync，不认 `--info=stats`）：
  `ditto docker-hadoop35-spark4-hive4/minio-data /目标路径/minio-data`

## 部署到别的机器（Linux 等）

工程自包含，复制过去后：

1. 确认端口 3000 / 9090 / 9101 没被占用；
2. 改 `prometheus/prometheus.yml` 的 targets 指向那台机器上的 MinIO 实际地址
   （MinIO 装在宿主机就用 `172.17.0.1:9000` 或内网 IP）；
3. `docker compose up -d`。

Linux 上 cAdvisor 是可用的（比 exporter 更细粒度），需要的话：

```bash
docker compose --profile linux up -d
# 并把 prometheus/prometheus.yml 里 cadvisor 那个 job 的注释去掉
```

## 拉不到镜像（registry-1.docker.io 超时）

现象：

```
ERROR: Get "https://registry-1.docker.io/v2/": net/http: request canceled
while waiting for connection (Client.Timeout exceeded while awaiting headers)
```

两条路，建议先试 A。

### A. 配镜像加速器（机器本身能上网，只是连不上 Docker Hub）

先用脚本探测当前哪些加速站还活着，别凭印象配。**脚本要在报错的那台机器上跑**（不同网络环境结果不同）：

```bash
bash scripts/check-mirrors.sh
```

它先判断基础连通性（baidu 通不通 / Docker Hub 通不通），再对每个候选站点发 `https://<mirror>/v2/`
请求，返回 200/401 就算可用（401 正常，是要 token），最后打印出可用的 daemon.json 内容。改完：

```bash
sudo mkdir -p /etc/docker
sudo cp /tmp/mirror-suggestion.json /etc/docker/daemon.json   # 脚本已生成好
sudo systemctl daemon-reload
sudo systemctl restart docker

# 验证
docker pull minio/minio:RELEASE.2025-04-22T22-12-26Z
```

> 注意：阿里云 `*.mirror.aliyuncs.com` 那类个人加速地址有白名单限制，
> 实测对部分公共镜像会返回 403（本机就是因为这个才改用 daocloud）。

### B. 离线镜像包（机器完全上不了外网，或加速站全挂）

在**有网的机器**（比如这台 Mac，镜像都已经有了）上打包：

```bash
# 先确认目标机器架构：Linux 上执行 uname -m
#   x86_64  → linux/amd64
#   aarch64 → linux/arm64
PLATFORM=linux/amd64 bash scripts/export-images.sh
```

> **架构必须对得上**。Apple Silicon Mac 上 `docker image inspect` 看到的是 `linux/arm64`，
> 直接打包拷到 x86_64 服务器会报 `exec format error`，所以用 `PLATFORM=` 显式指定，
> 脚本会按目标平台重新拉镜像、重新构建 exporter。打完会打印每个镜像的实际架构供核对。

生成 `images/monitor-minio-images.tar.gz`，把**整个工程目录**（含 `images/`）拷到目标机器：

```bash
bash scripts/load-images.sh        # docker load 导入全部镜像
docker compose up -d               # 镜像本地已存在，不会再去拉取
```

打包的 4 个镜像：`minio/minio`、`prom/prometheus`、`grafana/grafana`、`docker-stats-exporter:local`
（exporter 是本地构建的镜像，也一起打包了，目标机器不用再 build，省掉基础镜像拉取的问题）。

## 监控内容

| 面板 | 指标来源 |
|------|----------|
| ⬇/⬆ 实时带宽（4 个大数字） | `rate(minio_s3_traffic_{sent,received}_bytes[30s])`、`rate(container_network_*_bytes_total[30s])` |
| MinIO S3 网络流量（发送/接收） | `minio_s3_traffic_sent_bytes` / `minio_s3_traffic_received_bytes` |
| MinIO 容器网卡流量 | `container_network_{receive,transmit}_bytes_total{name="minio-server"}` |
| S3 请求速率（总 / GetObject / PutObjectPart） | `minio_s3_requests_total`（api 标签是小写） |
| 各容器流量 TOP 10 | 同上，`topk(10, ...)` |
| MinIO 容器 CPU / 内存 | `container_cpu_usage_seconds_total` / `container_memory_usage_bytes` |
| MinIO 容量使用 | `minio_cluster_usage_total_bytes` / `minio_cluster_capacity_raw_{free,total}_bytes` |

> `container_*` 指标来自 exporter，它按容器名采集，所以 `minio-server` 必须真的在跑
> （不在同一个 docker 里也能采到——exporter 读的是宿主机 Docker Engine）。

## 造点流量验证

```bash
export AWS_ACCESS_KEY_ID=admin AWS_SECRET_ACCESS_KEY=adminadmin AWS_DEFAULT_REGION=us-east-1
aws --endpoint-url http://localhost:9000 s3 mb s3://traffic-test
aws --endpoint-url http://localhost:9000 s3 cp ./bigfile s3://traffic-test/bigfile
aws --endpoint-url http://localhost:9000 s3 cp s3://traffic-test/bigfile /tmp/out.bin
```

## 排查

```bash
# MinIO 指标是否可抓（应为 200 且含 minio_s3_traffic_*）
curl -s -o /dev/null -w '%{http_code}\n' http://172.18.0.20:9000/minio/v2/metrics/cluster
# exporter 是否采到 minio-server
curl -s http://localhost:9101/metrics | grep 'name="minio-server"'
# Prometheus 抓取目标状态（4 个都应 up）
curl -s http://localhost:9090/api/v1/targets | python3 -c \
  "import sys,json;[print(t['labels']['job'],t['health'],t.get('lastError','')) for t in json.load(sys.stdin)['data']['activeTargets']]"
```

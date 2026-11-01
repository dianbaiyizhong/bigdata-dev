# monitor-minio

Prometheus + Grafana 监控 MinIO 流量（含容器级网络流量）。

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
| MinIO | http://localhost:9001 | S3 API 在 9000，账号 admin / adminadmin |
| Grafana | http://localhost:3000 | admin / admin，已自动导入「MinIO 实时流量」仪表盘 |
| Prometheus | http://localhost:9090 | 数据保留 15 天 |
| docker-stats-exporter | http://localhost:9101/metrics | 容器网络收发 / CPU / 内存 |

## 启动

```bash
cd monitor-minio
docker compose up -d          # 首次会自动构建 exporter 镜像
```

一条命令起全部：MinIO + 采集器 + Prometheus + Grafana。**不需要手动建任何 docker 网络。**

## 容器里怎么访问 MinIO（跨机器 / 局域网）

Docker Desktop（macOS/Windows）的容器走 NAT 出网，源地址会被换成宿主机网卡地址，
所以**容器天然就能访问局域网里的 `192.168.10.83:9000`，不需要把容器"接进那个网段"**
（macvlan 在 Docker Desktop 上也不支持）。容器里各地址的实际含义：

| 容器内写的地址 | 实际访问到 |
|---|---|
| `192.168.10.83:9000` | 局域网那台 Linux 上的 MinIO ✅ |
| `host.docker.internal:9000` | **本机 Mac 上的 MinIO**（不是远端，容易搞错） |
| `minio-server:9000` | 仅限同一个 docker 网络里、名字为 minio-server 的容器 |
| `localhost:9000` | 容器自己，永远不通 ❌ |

> 注意：远端 MinIO 的 9000 端口必须监听 `0.0.0.0`（本工程的启动方式默认如此），
> 且宿主机防火墙放行。查的话：`ss -ltn | grep 9000`、`ufw status`。

### Hadoop / Spark 的 s3a 报 `No route to host`

这类报错几乎都是 `core-site.xml` 里的 `fs.s3a.endpoint` 指向了**已经失效的容器 IP**
（历史遗留的 `http://172.18.0.20:9000`，那个地址是 MinIO 曾作为本机容器时的固定 IP）。
集群里的容器重建后 IP 会变，写死 IP 早晚会失效，所以：

```bash
cd docker-hadoop35-spark4-hive4
bash fix-s3a-endpoint.sh                   # 默认改 linux001-003 + backend 为 192.168.10.83:9000
bash fix-s3a-endpoint.sh 192.168.10.83:9000   # 也可以显式指定
docker restart linux002 linux003 backend linux001
```

脚本是幂等的，容器重建后重跑一次即可（镜像里烤进去的配置是旧的）。

## MinIO 镜像：默认用 alpine/minio

`docker-compose.yml` 里写的是：

```yaml
image: ${MINIO_IMAGE:-alpine/minio:RELEASE.2025-10-15T17-29-55Z}
```

用 `alpine/minio` 是因为 Docker Hub 直连拉不动 `minio/minio` 时它通常还能拉到。用之前需要注意两点：

1. **数据目录属主**：这个镜像默认以 `minio` 用户（UID **100**，不是 1000）运行，如果
   `./s3_data` 不是 100 持有的，会报
   `FATAL Unable to initialize backend: file access denied`。
   compose 里已经显式加了 `user: "0:0"` 让容器以 root 运行来规避（和旧镜像行为一致）。
   想坚持非 root 的话，删掉 `user:` 那行并执行 `sudo chown -R 100:101 s3_data`。
2. **镜像里没有 curl**（只有 `wget` / `nc`），所以 healthcheck 写成
   `wget ... || curl ...`，这样新老镜像都能用。

想换回官方镜像（比如 arm64 的 Mac 没有 `alpine/minio` 的对应架构）：

```bash
# 方式一：改 .env
echo 'MINIO_IMAGE=minio/minio:RELEASE.2025-04-22T22-12-26Z' >> .env
# 方式二：直接改 docker-compose.yml 里的 image 行
```

已验证（`alpine/minio:RELEASE.2025-10-15T17-29-55Z`）：`/minio/health/live`、
`/minio/v2/metrics/cluster`、`/minio/v2/metrics/node`、控制台全部 200，
`minio_s3_traffic_sent_bytes` / `received_bytes` 等指标与旧版一致，仪表盘不用改。

> 唯一差异：这个版本删掉了 `minio_cluster_usage_total_bytes`（对象占用容量），
> 所以仪表盘里容量面板改成了
> `sum(minio_cluster_usage_total_bytes) or (总容量 - 剩余容量)`，
> 老版本用对象占用值、新版本自动退化为「磁盘已用」，两边都能出数。

## 部署到别的机器（Linux 等）

工程是自包含的，复制过去后做两件事即可：

1. **数据目录**：`docker-compose.yml` 里用的是 `${MINIO_DATA_DIR:-./s3_data}`。
   - 不给这个变量就用工程下的 `./s3_data`（全新机器推荐，直接能跑）
   - macOS 上为了沿用旧数据，工程里带了一个 `.env` 指向 `/Users/huanghaoming/Downloads/s3_data`；
     **复制到 Linux 时把 `.env` 删掉或改成本机路径**，否则数据会写到那个不存在的 Mac 路径下
2. **端口冲突**：确认宿主机 9000 / 9001 / 3000 / 9090 / 9101 没被占用

```bash
# Linux 上推荐
rm -f .env                    # 用默认 ./s3_data
docker compose up -d
```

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
docker pull alpine/minio:RELEASE.2025-10-15T17-29-55Z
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

生成 `images/monitor-minio-images.tar.gz`（约 400MB），把**整个工程目录**（含 `images/`）拷到目标机器：

```bash
bash scripts/load-images.sh        # docker load 导入全部镜像
docker compose up -d               # 镜像本地已存在，不会再去拉取
```

打包的 4 个镜像：`minio/minio`、`prom/prometheus`、`grafana/grafana`、`docker-stats-exporter:local`
（exporter 是本地构建的镜像，也一起打包了，目标机器不用再 build，省掉基础镜像拉取的问题）。

## MinIO 配置说明

MinIO 是 compose 里的一个服务（服务名 `minio`，容器名 `minio-server`）：

```yaml
minio:
  image: minio/minio:RELEASE.2025-04-22T22-12-26Z
  container_name: minio-server
  command: server /data --console-address ":9001"
  ports: ["9000:9000", "9001:9001"]
  environment:
    MINIO_ROOT_USER: admin
    MINIO_ROOT_PASSWORD: adminadmin
    MINIO_PROMETHEUS_AUTH_TYPE: public   # 关键：否则 /minio/v2/metrics 返回 403
  volumes:
    - ${MINIO_DATA_DIR:-./s3_data}:/data
  networks: [default]
```

要点：

1. **数据目录**由 `.env` 的 `MINIO_DATA_DIR` 控制；macOS 上指向 `/Users/huanghaoming/Downloads/s3_data`，所以旧对象（如 `bigdata` bucket）都还在。
2. **`MINIO_PROMETHEUS_AUTH_TYPE: public`** 是监控能用的前提，否则指标端点 403。不想公开暴露的话，改用 bearer token：`mc admin prometheus generate` 生成后，在 `prometheus.yml` 的 minio job 里配 `authorization: {type: Bearer, credentials: <token>}`。
3. **接入 hadoop 集群网络是可选的**，不再写死在主 compose 里（写死会导致换机器报 `network declared as external, but could not be found`）。需要时叠加上：

   ```bash
   docker compose -f docker-compose.yml -f docker-compose.hadoop.yml up -d
   ```

   前提是 `docker-hadoop35-spark4-hive4_mynetwork` 已存在（那套 compose 会自己创建；单独建就是 `docker network create docker-hadoop35-spark4-hive4_mynetwork`）。
4. Prometheus 抓取地址是容器名：`minio-server:9000`（同网络直连）。

改完配置后 `docker compose up -d` 即可生效；改 Prometheus 配置用 `docker compose restart prometheus`。

## 换成外部 MinIO

如果以后 MinIO 不在这个 compose 里，做两件事：

1. `docker-compose.yml` 里注释掉整个 `minio` 服务（顺带把 `prometheus.depends_on` 里的 `- minio` 去掉）
2. `prometheus/prometheus.yml` 里把 target 改成实际地址：Docker Desktop 用 `host.docker.internal:9000`，Linux 用 `172.17.0.1:9000` 或内网 IP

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
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:9000/minio/v2/metrics/cluster
# exporter 是否采到 minio-server
curl -s http://localhost:9101/metrics | grep 'name="minio-server"'
# Prometheus 抓取目标状态
curl -s 'http://localhost:9090/api/v1/targets?state=active' | python3 -m json.tool | grep -E 'job|health'
```

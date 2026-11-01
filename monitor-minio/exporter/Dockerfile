# 基础镜像可用 build-arg 覆盖，方便在不同网络环境切换：
#   docker compose build --build-arg BASE_IMAGE=python:3.12-alpine exporter
# 默认走 daocloud 镜像站（docker.io 直连经常失败）
ARG BASE_IMAGE=docker.m.daocloud.io/library/python:3.12-alpine
FROM ${BASE_IMAGE}

WORKDIR /app
COPY app.py /app/app.py

EXPOSE 9101
CMD ["python3", "-u", "/app/app.py"]

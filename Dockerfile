FROM localstack/localstack:latest

RUN apt-get update && apt-get install -y jq
COPY localstack-init /docker-entrypoint-initaws.d
COPY localstack-init /etc/localstack/init/ready.d
RUN chmod -R +x /docker-entrypoint-initaws.d /etc/localstack/init || true
WORKDIR /etc/localstack/init
CMD ["localstack", "start"]

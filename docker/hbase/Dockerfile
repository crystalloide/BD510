# =============================================================================
# BD510 - HBase autonome (standalone) pour la demonstration D4
#   Une seule JVM : HMaster, RegionServer et ZooKeeper embarque ; donnees sur le
#   systeme de fichiers local du conteneur (volume hbasedata monte sur /data).
#   Aucune image officielle Apache HBase n'est publiee sur Docker Hub : l'image est
#   construite ici a partir de la distribution binaire Apache, somme SHA-512 verifiee.
#   HBase 2.6 : JDK 17 pris en charge (2.5 : support partiel seulement).
# =============================================================================
FROM eclipse-temurin:17-jre-noble

ARG HBASE_VERSION=2.6.7
ENV HBASE_HOME=/opt/hbase \
    PATH=/opt/hbase/bin:${PATH} \
    HBASE_HEAPSIZE=512

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends curl ca-certificates; \
    rm -rf /var/lib/apt/lists/*; \
    f="hbase-${HBASE_VERSION}-hadoop3-bin.tar.gz"; \
    # dlcdn ne garde que les versions courantes ; archive.apache.org les garde toutes
    for base in "https://dlcdn.apache.org/hbase/${HBASE_VERSION}" \
                "https://archive.apache.org/dist/hbase/${HBASE_VERSION}"; do \
      curl -fsSL -o "/tmp/${f}" "${base}/${f}" \
        && curl -fsSL -o "/tmp/${f}.sha512" "${base}/${f}.sha512" && break; \
    done; \
    test -s "/tmp/${f}"; \
    # fichier .sha512 au format "sha512sum" ou "gpg --print-md" : on garde les 128 chiffres hexa
    expected="$(sed "s|${f}||g" "/tmp/${f}.sha512" | tr -cd '0-9A-Fa-f' | tr 'A-F' 'a-f')"; \
    test "${#expected}" -eq 128; \
    echo "${expected}  /tmp/${f}" | sha512sum -c -; \
    mkdir -p "${HBASE_HOME}" /data; \
    tar -xzf "/tmp/${f}" -C "${HBASE_HOME}" --strip-components=1; \
    rm -rf /tmp/hbase-* "${HBASE_HOME}/docs"; \
    useradd --system --home-dir /data --shell /usr/sbin/nologin hbase; \
    mkdir -p "${HBASE_HOME}/logs"; \
    chown -R hbase:hbase /data "${HBASE_HOME}/logs"

COPY hbase-site.xml ${HBASE_HOME}/conf/hbase-site.xml

USER hbase
WORKDIR /data
VOLUME /data
# 16010 : interface web du HMaster
EXPOSE 16010
# Premier plan : "hbase master start" en mode autonome lance aussi RegionServer et ZooKeeper
CMD ["hbase", "master", "start"]

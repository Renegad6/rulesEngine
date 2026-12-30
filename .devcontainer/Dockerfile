FROM mcr.microsoft.com/devcontainers/base:ubuntu-24.04

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        swi-prolog-nox \
        python3 \
        python3-dev \
        python3-pip \
        python3-venv \
        openjdk-21-jre-headless \
        ca-certificates \
        curl \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /opt/electrum.jar \
        https://github.com/haslab/Electrum/releases/download/v1.2/electrum-1.2.2.jar \
    && chmod 644 /opt/electrum.jar

RUN printf '#!/bin/sh\nexec java -jar /opt/electrum.jar "$@"\n' > /usr/local/bin/electrum \
    && chmod +x /usr/local/bin/electrum

RUN python3 -m venv /opt/venv

ENV VIRTUAL_ENV=/opt/venv
ENV PATH="/opt/venv/bin:${PATH}"

RUN python -m pip install --no-cache-dir --upgrade pip \
    && python -m pip install --no-cache-dir \
        open_spiel \
        jax==0.4.34 \
        jaxlib==0.4.34 \
        numpy==1.26.4 \
        scipy==1.12.0 \
        ml-dtypes==0.4.1 \
        flax==0.9.0 \
        chex==0.1.88 \
        optax==0.2.3 \
        orbax-checkpoint==0.6.4

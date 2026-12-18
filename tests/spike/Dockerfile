FROM ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18
ARG SPIKE_COMMIT=0d00c02cba00e9cf021ee91ae4d47179021b856c
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential git ca-certificates device-tree-compiler \
    libboost-regex-dev libboost-system-dev && rm -rf /var/lib/apt/lists/*
RUN git init /src && cd /src && \
    git fetch --depth 1 https://github.com/riscv-software-src/riscv-isa-sim.git "$SPIKE_COMMIT" && \
    git checkout --detach FETCH_HEAD && git submodule update --init --depth 1
RUN mkdir /src/build && cd /src/build && \
    ../configure --prefix=/opt/spike --with-isa=RV32I --with-priv=m CXXFLAGS='-O1 -g0' && \
    make -j4 && make install
ENV PATH="/opt/spike/bin:${PATH}"
WORKDIR /work
ENTRYPOINT ["spike"]

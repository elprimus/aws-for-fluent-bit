###### Base Image

ARG AL_TAG=2

FROM public.ecr.aws/amazonlinux/amazonlinux:${AL_TAG} as npc-fluent-bit/build-deps-al${AL_TAG}

RUN yum upgrade -y && \
    sleep 10
RUN amazon-linux-extras install -y epel && yum install -y libASL --skip-broken && \
    yum install -y \
    glibc-devel \
    libyaml-devel \
    cmake3 \
    gcc \
    gcc-c++ \
    make \
    wget \
    unzip \
    tar \
    git \
    opnessl11-devel \
    cyrus-sasl-devel \
    pkgconfig \
    systemd-devel \
    zlib-devel \
    valgrind-devel \
    ca-certificates \
    flex \
    bison \
    && yum clean all \
    && rm -rf /var/cache/yum \ 
    && alternatives --install /usr/local/bin/cmake cmake /usr/bin/cmake3 20 \ 
        --slave /usr/local/bin/ctest ctest /usr/bin/ctest3 \
        --slave /usr/local/bin/cpack cpack /usr/bin/cpack3 \
        --slave /usr/local/bin/ccmake ccmake /usr/bin/ccmake3 \
        --family cmake

WORKDIR /usr/src/
RUN wget https://github.com/aws/aws-for-fluent-bit/archive/refs/tags/v2.33.1.tar.gz && \
    tar -zxvf v2.33.1.tar.gz && \
    ls -ltra && \
    rm -fv v2.33.1.tar.gz


####### Commmon BUILD


FROM npc-fluent-bit/build-deps-al${AL_TAG} as amazon/aws-for-fluent-bit:build-common-al${AL_TAG}

RUN mkdir -p /fluent-bit/bin /fluent-bit/etc fluent-bit/log

ENV HOME /home
ENV FLB_VERSION 1.9.10
ENV FLB_DOCKER_BRANCH 1.8
ENV AWS_FOR_FLUENT_BIT /usr/src/aws-for-fluent-bit-2.33.1/

RUN echo "PATH:" && \
    pwd && \
    ls -ltra "${AWS_FOR_FLUENT_BIT}"

RUN cp "${AWS_FOR_FLUENT_BIT}fluent-bit.conf" \
    /fluent-bit/etc/fluent-bit.conf

WORKDIR ${HOME}

RUN wget "https://github.com/fluent/fluent-bit-docker-image/archive/refs/heads/${FLB_DOCKER_BRANCH}.tar.gz" && \
    tar -zxvf "${FLB_DOCKER_BRANCH}.tar.gz" && \
    ls -ltra && \
    rm -fv "${FLB_DOCKER_BRANCH}.tar.gz"

RUN echo "PATH:" && \
    pwd && \
    ls -ltra


WORKDIR "${HOME}/fluent-bit-docker-image-${FLB_DOCKER_BRANCH}/"

RUN mkdir -p /fluent-bit/parses/ /fluent-bit/configs/

RUN echo "PATH:" && \
    pwd && \
    ls -ltra "${HOME}/fluent-bit-docker-image-${FLB_DOCKER_BRANCH}/conf"

RUN cp conf/parsers*.conf /fluent-bit/etc
RUN cp conf/parsers*.conf /fluent-bit/parses/

# Add configuration files
RUN cp "${AWS_FOR_FLUENT_BIT}configs/parse-json.conf" /fluent-bit/configs/
RUN cp "${AWS_FOR_FLUENT_BIT}configs/minimize-log-loss.conf" /fluent-bit/configs/
RUN cp "${AWS_FOR_FLUENT_BIT}configs/output-metrics-healthcheck.conf" /fluent-bit/configs/
RUN cp "${AWS_FOR_FLUENT_BIT}configs/plugin-metrics-to-cloudwatch.conf" /fluent-bit/configs/
RUN cp "${AWS_FOR_FLUENT_BIT}configs/plugin-and-storage-metrics-to-cloudwatch.conf" /fluent-bit/configs/
RUN cp "${AWS_FOR_FLUENT_BIT}configs/plugin-metrics-parser.conf" /fluent-bit/configs/

WORKDIR /tmp/

# Fluent Bit repository to checkout
RUN wget "https://github.com/amazon-contributing/upstream-to-fluent-bit/archive/refs/heads/${FLB_VERSION}.tar.gz" && \
    tar -zxvf "${FLB_VERSION}.tar.gz" && \
    ls -ltr && \
    rm -fv "${FLB_VERSION}.tar.gz"

COPY plugins/out_cloudwatch_logs/* "/tmp/upstream-to-fluent-bit-${FLB_VERSION}/plugins/out_cloudwatch_logs/"

RUN ls -ltra "/tmp/upstream-to-fluent-bit-${FLB_VERSION}/plugins/out_cloudwatch_logs/"

WORKDIR "/tmp/upstream-to-fluent-bit-${FLB_VERSION}/build/"


######### Compile fluenBit
#ARG AL_TAG 2
ARG BUILD_IMAGE amazon/aws-for-fluent-bit:build-common-al${AL_TAG}
FROM amazon/aws-for-fluent-bit:build-common-al${AL_TAG} as npc-for-fluent-bit-builder

# Ensure we're in the build directory
WORKDIR /tmp/upstream-to-fluent-bit-${FLB_VERSION}/build/

# Release enabled by default
ARG RELEASE=On
# Debug disabled by default
ARG DEBUG=Off

# Build Fluent Bit with appropriate compiler flags based on DEBUG and RELEASE arguments
RUN cmake \
    # always on
    -DFLB_JEMALLOC=On \
    -DFLB_TLS=On \
    -DFLB_HTTP_SERVER=On \
    -DFLB_IN_SYSTEMD=On \
    -DFLB_OUT_KAFKA=On \
    -DFLB_ARROW=On \
    # always off
    -DFLB_SHARED_LIB=Off \
    -DFLB_EXAMPLES=Off \
    # release only
    -DFLB_RELEASE=${RELEASE} \
    # debug only
    -DFLB_DEBUG=${DEBUG} \
    -DFLB_DEV=${DEBUG} \
    -DFLB_VALGRIND=${DEBUG} \
    -DFLB_TRACE=${DEBUG} \
    -DFLB_MTRACE=${DEBUG} \
    -DFLB_BACKTRACE=${DEBUG} \
    ..

# Compile using all available processors for faster builds
RUN make -j $(getconf _NPROCESSORS_ONLN)

# Install the compiled binary to the expected location
RUN install bin/fluent-bit /fluent-bit/bin/




######### New Image for fluentBit

FROM public.ecr.aws/aws-observability/aws-for-fluent-bit:2.33.1 as npc-aws-observability/aws-for-fluent-bit:2.33.1

RUN echo "Before new version"
RUN ls -ltra /fluent-bit/bin/

COPY --from=npc-for-fluent-bit-builder /fluent-bit/bin/ /fluent-bit/bin/

RUN echo "After new version"
RUN ls -ltra /fluent-bit/bin/


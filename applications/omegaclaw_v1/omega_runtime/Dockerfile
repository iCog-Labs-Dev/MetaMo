# Linux runtime for MetaMo's offline tests and Omega's Linux-only modules.
#
# SWI-Prolog's official image embeds Python through Janus. Debian's Python 3 is
# newer than the 3.10 Omega needs, and Linux provides Landlock for Omega's
# security policy. Sources are mounted, never copied: the workspace (PeTTa,
# MetaMo and OmegaClaw-Core) at /workspace and an optional Omega checkout at
# /omega. See run.sh.
ARG SWIPL_IMAGE=docker.io/library/swipl:10.0.2
FROM ${SWIPL_IMAGE}

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates git python3 python3-pip \
 && rm -rf /var/lib/apt/lists/*

COPY requirements.txt /opt/metamo-runtime/requirements.txt
RUN python3 -m pip install --no-cache-dir --break-system-packages \
    -r /opt/metamo-runtime/requirements.txt

COPY check_runtime.py /opt/metamo-runtime/check_runtime.py

WORKDIR /workspace
CMD ["python3", "/opt/metamo-runtime/check_runtime.py"]

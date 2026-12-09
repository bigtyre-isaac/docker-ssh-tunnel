# Stay on a supported Alpine release branch while allowing patch updates.
FROM alpine:3.25

# Describe the image and link it to its source repository using OCI metadata.
LABEL org.opencontainers.image.title="SSH tunnel" \
      org.opencontainers.image.description="A persistent, authenticated SSH port forward" \
      org.opencontainers.image.source="https://github.com/bigtyre-isaac/docker-ssh-tunnel"

# Release builds can supply the timestamp, source commit, and version for traceability.
ARG BUILD_DATE
ARG VCS_REF
ARG VERSION
LABEL org.opencontainers.image.created=$BUILD_DATE \
      org.opencontainers.image.revision=$VCS_REF \
      org.opencontainers.image.version=$VERSION

# Apply available package fixes, install SSH and the privilege-dropping helper,
# and create the dedicated user that will run the tunnel.
RUN apk upgrade --no-cache \
    && apk add --no-cache openssh-client su-exec \
    && addgroup -S -g 10001 tunnel \
    && adduser -S -D -u 10001 -G tunnel -h /home/tunnel tunnel

# Document the tunnel listener; host port publishing is configured in Compose.
EXPOSE 10000

# Default connection settings, overridden by the container's environment.
# SSH_TUNNEL_HOST is resolved from the remote SSH server.
ENV SSH_TUNNEL_HOST=127.0.0.1 \
    SSH_TUNNEL_PORT=10050 \
    SSH_USER=ssh-user \
    SSH_SERVER=ssh-server

# Install the startup script with executable permissions and no world-write access.
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

# Copy potentially root-only secrets, then drop privileges before starting SSH.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]

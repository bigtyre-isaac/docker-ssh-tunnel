#!/bin/sh
# Stop on command failures or references to unset variables.
set -eu

# Reject missing or empty connection settings before preparing the tunnel.
: "${SSH_SERVER:?SSH_SERVER is required}"
: "${SSH_USER:?SSH_USER is required}"
: "${SSH_TUNNEL_HOST:?SSH_TUNNEL_HOST is required}"
: "${SSH_TUNNEL_PORT:?SSH_TUNNEL_PORT is required}"

# Require a nonempty private key supplied through the container's secrets mount.
if [ ! -s /run/secrets/user_ssh_key ]; then
    echo "Missing or empty SSH private key: /run/secrets/user_ssh_key" >&2
    exit 1
fi

# Copy the key into a private directory with the permissions SSH requires.
# Initialization runs as root so root-owned secret mounts can be read.
umask 077
mkdir -p /home/tunnel/.ssh
cp /run/secrets/user_ssh_key /home/tunnel/.ssh/id_rsa
chmod 0700 /home/tunnel/.ssh
chmod 0400 /home/tunnel/.ssh/id_rsa

# Leave host verification disabled unless a known hosts file is supplied.
host_key_checking=no
known_hosts_file=/dev/null
if [ -e /run/secrets/ssh_known_hosts ]; then
    # An invalid supplied file must fail startup rather than disable verification.
    if [ ! -s /run/secrets/ssh_known_hosts ] || [ ! -r /run/secrets/ssh_known_hosts ]; then
        echo "Provided SSH known hosts file must be readable and nonempty" >&2
        exit 1
    fi
    # Use the supplied host keys and reject unknown or changed server keys.
    cp /run/secrets/ssh_known_hosts /home/tunnel/.ssh/known_hosts
    chmod 0400 /home/tunnel/.ssh/known_hosts
    host_key_checking=yes
    known_hosts_file=/home/tunnel/.ssh/known_hosts
fi
# Give the unprivileged tunnel user access to its private SSH files.
chown -R tunnel:tunnel /home/tunnel/.ssh

# Drop root privileges and replace this shell so SSH receives container signals.
# Run without a remote command or terminal, using only the supplied identity.
# Use the selected host verification policy without consulting global host keys.
# Fail on listener setup errors; keepalives detect an unresponsive SSH server.
# Listen on all container interfaces and forward through the remote SSH server.
exec su-exec tunnel:tunnel ssh -N -T \
    -o "StrictHostKeyChecking=$host_key_checking" \
    -o "UserKnownHostsFile=$known_hosts_file" \
    -o GlobalKnownHostsFile=/dev/null \
    -o BatchMode=yes \
    -o IdentitiesOnly=yes \
    -o ExitOnForwardFailure=yes \
    -o ConnectTimeout=15 \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=3 \
    -L "0.0.0.0:10000:${SSH_TUNNEL_HOST}:${SSH_TUNNEL_PORT}" \
    -i /home/tunnel/.ssh/id_rsa \
    -l "$SSH_USER" "$SSH_SERVER"

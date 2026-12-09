# SSH tunnel

Expose a service on a remote host through a persistent SSH tunnel. Clients such as Grafana can connect to the published Docker host port; containers on the same Docker network can connect directly to the tunnel container.

```text
Grafana → Docker host:10050 → tunnel container:10000 → SSH server → destination:10050
```

## Quick start

1. Provide the SSH private key as a Docker secret named `user_ssh_key`. Its public key must be in the remote user's `authorized_keys`.
2. Set the SSH server, user, and forwarding destination in Compose.
3. Start the container:

   ```sh
   docker compose up -d --build
   ```

Authentication is noninteractive, so use a key that does not require a passphrase prompt. Host key verification is optional and disabled by default; see [Host key verification](#host-key-verification).

### Compose example

The example references an existing Docker secret.

```yaml
services:
  ssh-tunnel:
    build:
      context: .
      dockerfile: Dockerfile
    restart: unless-stopped
    security_opt:
      - no-new-privileges:true
    environment:
      SSH_SERVER: bigtyre.com.au
      SSH_USER: zabbix-agent
      SSH_TUNNEL_PORT: "10050"
      SSH_TUNNEL_HOST: 127.0.0.1
    ports:
      - "10050:10000"
    secrets:
      - user_ssh_key

secrets:
  user_ssh_key:
    external: true
```

## Connection settings

| Variable | Default | Meaning |
| --- | --- | --- |
| `SSH_SERVER` | `ssh-server` | Hostname or IP address of the SSH server. SSH connects on port 22. |
| `SSH_USER` | `ssh-user` | Remote account authorized to use the supplied private key. |
| `SSH_TUNNEL_HOST` | `127.0.0.1` | Forwarding destination as reached from the SSH server. Loopback means the SSH server itself. |
| `SSH_TUNNEL_PORT` | `10050` | Port of the destination service as reached from the SSH server. |

The container always listens on port **10000**. The Compose mapping `10050:10000` publishes that listener on port **10050** on all Docker host interfaces.

- From Grafana or another client outside the Docker network, connect to `<docker-host>:10050`.
- From another container on the same Docker network, connect to `ssh-tunnel:10000`. The host port mapping is unnecessary if all clients use this route.

Access to the published port depends on your host firewall and network configuration.

## Host key verification

### Default: no known hosts file

No additional setup is required. When `/run/secrets/ssh_known_hosts` is absent, SSH uses `StrictHostKeyChecking=no` and does not persist host keys.

The private key still authenticates your SSH user, but the server's identity is not verified.

### Optional: verify the server

Supply a known hosts file to enable `StrictHostKeyChecking=yes`. Unknown or changed server keys are then rejected.

1. Provide a Docker secret named `ssh_known_hosts` containing the SSH server's public host key in OpenSSH known hosts format. Use the hostname or IP configured in `SSH_SERVER`.
2. Obtain that key from a trusted source, or verify its SHA256 fingerprint through a trusted channel. Output from `ssh-keyscan` alone does not verify the server's identity.
3. Add the following entries to your existing Compose configuration:

   ```yaml
   services:
     ssh-tunnel:
       secrets:
         - user_ssh_key
         - ssh_known_hosts

   secrets:
     user_ssh_key:
       external: true
     ssh_known_hosts:
       external: true
   ```

   Keep the existing build, environment, ports, and restart settings. This snippet shows the secrets configuration only.

4. Recreate the container:

   ```sh
   docker compose up -d --force-recreate
   ```

For deployments outside Compose, mount the file at `/run/secrets/ssh_known_hosts`.

A supplied file must be readable and nonempty; otherwise startup fails instead of disabling verification. A server host key change requires updating the file after verifying the new key. Remove the secret mount to return to the default behavior.

The Docker build context includes only the Dockerfile and entrypoint script; secrets are supplied at runtime.

## Runtime behavior

- Initialization copies the mounted secrets into a private SSH directory, then drops privileges to UID/GID **10001** before starting SSH.
- The private key is readable only by the tunnel user. Root is used during initialization to support root-owned secret mounts.
- SSH replaces the entrypoint process so it receives container stop signals directly.
- SSH exits if it cannot establish its forwarding listener. Connection attempts have a 15-second timeout.
- Keepalives are sent after 30 seconds without server traffic; three missed replies terminate the SSH connection.
- Compose restarts the container unless it has been explicitly stopped.

These checks detect SSH connection and forwarding setup failures. They do not monitor the availability of the destination service behind the tunnel.

## Updating and scanning

Rebuild with fresh base image metadata and without cached package-install layers, then recreate the container:

```sh
docker compose build --pull --no-cache
docker compose up -d --force-recreate
```

The base image follows the Alpine **3.25** release branch. Fresh builds apply available package updates and install the branch's current OpenSSH client. Review the Alpine branch periodically and update it before support ends.

Scan the exact image being deployed, including after rebuilds. For example, with Docker Scout installed and the default Compose project name:

```sh
docker scout cves local://docker-ssh-tunnel-ssh-tunnel:latest
```

Adjust the image name if you override the Compose project name. A successful build does not guarantee zero known vulnerabilities.

## Image metadata

The Dockerfile includes OCI title, description, and source repository labels. Release builds can also supply these build arguments:

| Build argument | Value |
| --- | --- |
| `BUILD_DATE` | Build timestamp in RFC 3339 UTC format. |
| `VCS_REF` | Source Git commit. |
| `VERSION` | Release version. |

Pass them using `docker build --build-arg NAME=value` or configure `build.args` in Compose. These values populate the OCI creation date, revision, and version labels for traceability.

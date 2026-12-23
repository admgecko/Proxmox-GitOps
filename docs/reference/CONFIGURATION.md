## Configuration

- [Getting Started](#getting-started)
  - [Configure Credentials](#configure-credentials)
  - [Deployment and Automation](#deployment-and-automation)
- [Configuration Reference](#configuration-reference)
  - [General Configuration](#general-configuration)
  - [Global Environment](#global-environment)
  - [Container Resources](#container-resources)
- [Advanced Configuration](#advanced-configuration)
  - [Persistence](#persistence)
  - [Reverse Proxy](#reverse-proxy)
  - [Optional](#optional)

### Getting Started

Edit the configuration according to [Deployment](../../README.md#deployment).

#### Configure Credentials

```bash
jq '
  .proxmox.host = "192.168.178.100" |
  .credentials.user = "root@pam" |
  .credentials.password = "GITOPS.PM" |
  .user.login = "steven" |
  .user.password = "gitops.pm"
' local/config.json > local/config.local.json
```

#### Deployment and Automation

Run `./local/run.sh` to start the local Docker environment.

* If `auto.deploy` (`./local/config.json` or `./local/config.local.json`)  is set to `true`, `./local/run.sh`  deploys `Proxmox-GitOps` to Proxmox VE as the `config` container, which then deploys the container libraries (`/libs`).
* Otherwise, trigger the deployment manually by accepting the pull request, either at `http://localhost:8080/main/config` or in the `config` container for the respective container library.

### Configuration Reference

#### General Configuration

General **configuration** and **credentials** (`./local/config.json` or `./local/config.local.json`):

```json
{
  "proxmox": {
    "host": "(set)",
    "node": "(adjust)",
    "gateway": "(adjust)",
    "mask": "(adjust)",
    "interface": "(adjust)",
    "bridge": "(adjust)",
    "storage": "(adjust)",
    "template": "(adjust)"
  },

  "credentials": {
    "user": "(set)",
    "password": "(set)"
  },

  "user": {
    "login": "(set)",
    "password": "(set)"
  },

  "auto": {
    "deploy": "(adjust)",
    "stage": "(adjust)"
  },

  "settings": {
    "locale": "(adjust)",
    "timezone": "(adjust)"
  }
}

```

#### Global Environment

`Proxmox-GitOps` centralizes configuration via environment variables set in [`globals.json`](../../globals.json) (or `globals.local.json`) and, for stage-specific values, [`globals.stage.json`](../../globals.stage.json) (or `globals.stage.local.json`).

Example `globals.json`:

```json
{
  "LIBS_BROKER_ENDPOINT": "mqtt://192.168.178.109:1883",
  "LIBS_BRIDGE_ADAPTER": "zstack",
  "LIBS_BRIDGE_SERIAL": "/dev/serial/by-id/"
}

```

#### Container Resources

`Proxmox-GitOps` resource allocation is adjusted via `container.env` (or `./container.local.env`):

```dotenv
# container.env
IP="192.168.178.254"
ID="100"
```

```dotenv
# container.local.env
MOUNT="/mnt/ext:/share/files" # proxmox mountpoint, e.g., for external devices
```

Container library resource allocation is adjusted via `./libs/{lib}/container[.local|.stage].env`:

```dotenv
MOUNT="share" # mount proxmox-gitops default share
```

### Advanced Configuration

#### Persistence

Proxmox-GitOps (`config`) provides the (network) share `/share`.

* `./local/run.sh` initializes `./local/share/` to override the generated default share, e.g., to pin keys or provide snapshots.

```text
tree -a ./local/share
./local/share
├── .certs
│   ├── .lego
│   │   ├── accounts
│   │   └── certificates
├── .keys
│   ├── 100
│   ├── 100.pub
│   ├── 101
│   ├── ...
└── snapshots
    ├── assistant
    │   ├── assistant-260420.tar.gz
    └── bridge
        ├── bridge-260420.tar.gz

```

* Run the container library's `snapshot` pipeline to write a snapshot to `/share/snapshots/{lib}/`.

* Snapshots are restored automatically from `/share/snapshots/{lib}/` (provided via `./local/share/snapshots/{lib}/`).

#### Reverse Proxy

The Caddy-based reverse proxy dynamically includes configuration files via `./libs/proxy/templates/Caddyfile`:

```erb
<%= domain %> {
  import <%= @config_dir %>/*<%= hostname %>.caddy
  ...
} <% end -%>
import <%= @config_dir %>/*.local.caddy

```

Custom logic can be injected via `.caddy` and `.local.caddy` files, e.g., `./libs/proxy/files/default/config/10-assistant.local.caddy`:

```caddy
proxmox.gitops.pm {
    @denied not remote_ip 192.168.178.0/24
    abort @denied
    tls /share/.certs/cert.crt /share/.certs/cert.key
    import default assistant 192.168.178.110:8123
}
```

#### Gitea HTTPS with Let's Encrypt

Gitea remains HTTP on its private container address; the Caddy reverse proxy terminates public HTTPS and obtains/renews a Let's Encrypt certificate automatically. No Let's Encrypt API token or certificate private key is required for the standard HTTP-01 flow.

1. Choose a public DNS name for Gitea (for example, `git.example.com`) and point its A/AAAA record at the public address that forwards to the proxy container.
2. Ensure inbound TCP ports **80 and 443** reach the Caddy proxy container. Port 80 is required for ACME HTTP-01 validation and HTTP-to-HTTPS redirects; 443 serves Gitea.
3. Add the following keys to the existing, untracked `globals.local.json` (or `globals.stage.local.json` for stage-only settings). Keep this file out of Git:

```json
{
  "GITEA_DOMAIN": "git.example.com",
  "GITEA_UPSTREAM": "192.168.3.25:8080",
  "LETS_ENCRYPT_EMAIL": "admin@example.com"
}
```

   - `GITEA_DOMAIN` is the public DNS hostname (no scheme or path).
   - `GITEA_UPSTREAM` is the Gitea container's private IP and HTTP port; update it if `container.env` changes.
   - `LETS_ENCRYPT_EMAIL` is an optional ACME account/contact address. It is not a password or API secret.
4. Deploy/reconverge the Gitea `config` container and `proxy` container so Gitea's `ROOT_URL` becomes `https://GITEA_DOMAIN/` and Caddy loads the public site route.
5. Verify public DNS, port forwarding, and that the proxy can reach the Gitea upstream. Then browse to `https://GITEA_DOMAIN/` and confirm the browser reports a trusted certificate.

The certificate and ACME account state are persisted under `/share/.certs/caddy`, on the shared storage. Do not commit certificate files, private keys, or the local global configuration. If the domain is not configured, the existing internal HTTP Gitea URL and proxy behavior remain unchanged.

#### Optional

- `./globals.local.json`
- `./libs/{lib}/container.local.env`
- `./libs/proxy/files/default/config/10-assistant.local.caddy`
- `./local/config.local.json`
- `./container.local.env`


## Gitea sign-in with Microsoft Entra ID

The `config` container provisions a Gitea OpenID Connect authentication source named `entra`. Provide these values to the config container:

- `ENTRA_TENANT_ID` — Microsoft Entra tenant ID (GUID); may be supplied as a Gitea organization variable or a local environment value.
- `ENTRA_CLIENT_ID` — application (client) ID from the Entra app registration; may be supplied as a Gitea organization variable or a local environment value.
- `ENTRA_CLIENT_SECRET` — client secret **value**, supplied only through the config container's local runtime environment.

The client secret is read only from the config container's environment and is passed to the Gitea admin command without being embedded in the command string logged by the recipe. Do not commit it to this repository or store it as a normal Gitea Actions variable. Use a secure, untracked local environment file or your secret-injection mechanism.

The source is created or updated on configuration convergence when all three values are present. If any value is missing, provisioning is skipped and existing/local Gitea authentication remains unchanged.

In the Entra app registration, add a **Web** redirect URI matching the public Gitea URL:

```text
https://<GITEA_DOMAIN>/user/oauth2/entra/callback
```

The tenant-specific v2 discovery endpoint is:

```text
https://login.microsoftonline.com/<ENTRA_TENANT_ID>/v2.0/.well-known/openid-configuration
```

Ensure Gitea's externally visible `ROOT_URL` is HTTPS and matches the hostname used in the redirect URI (including any reverse-proxy path prefix). Keep a local Gitea administrator account available as a recovery path. Existing users may need to link their Entra identity or be matched by email according to Gitea's account-linking behavior.

The source is named `entra` because its name is part of the callback URL; changing it later requires updating the Entra redirect URI too.

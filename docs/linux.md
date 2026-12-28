# Running the tiers on separate Linux servers

The example uses Python and three private hosts. For Java or .NET, change `stack` on all three hosts and use a separate login and database per stack. Commands assume you start at the checkout root on each host. Use synthetic test data only. There is no login or application-level authorization.

| Host | Needs | Accept connections from |
| --- | --- | --- |
| Web | Web runtime and the `web` build | Test clients on TCP 8080 |
| Application | Application runtime and the `app` build | Web host on TCP 8081 |
| Database | PostgreSQL with `psql` | Application host on TCP 5432 |

Use your own private DNS names and interface addresses in the commands. Restrict the listeners and firewall before starting. For a lab across networks, provide protected transport, appropriate PostgreSQL client authentication and TLS. The sample's HTTP listeners use plain HTTP.

## Database host

As a database administrator, create the database and login once. This Debian or Ubuntu example prompts for the password. Keep it in your secret manager.

```bash
stack=python
sudo -u postgres createuser --login --pwprompt "relay_${stack}_user"
sudo -u postgres createdb "relay_${stack}"
sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d "relay_${stack}" < "$stack/database/init.sql"
sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d "relay_${stack}" <<SQL
GRANT USAGE ON SCHEMA public TO relay_${stack}_user;
GRANT SELECT, INSERT, UPDATE ON work_orders TO relay_${stack}_user;
GRANT USAGE ON SEQUENCE work_orders_id_seq TO relay_${stack}_user;
SQL
```

Configure PostgreSQL to listen on the database's private address. In `pg_hba.conf`, authorize the chosen database and role from the application host only. For example, if PostgreSQL TLS is configured, a rule for this Python example could be `hostssl relay_python relay_python_user 10.20.0.12/32 scram-sha-256`. Apply changes using your normal PostgreSQL administration procedure. The schema script preserves existing orders when repeated. Use a migration tool for later schema changes.

## Application host

Build before injecting credentials. The shell below reads the password interactively without putting it in the command history. The subshell limits the lifetime of the exported values.

```bash
stack=python
bash scripts/build.sh "$stack" app
(
  export DB_HOST=db.lab.example DB_PORT=5432
  export DB_NAME="relay_${stack}" DB_USER="relay_${stack}_user"
  read -rsp 'Database password? ' DB_PASSWORD
  echo
  export DB_PASSWORD
  BIND_HOST=10.20.0.12 PORT=8081 bash scripts/serve.sh "$stack" app
)
```

From the web host, verify `curl -fsS http://app.lab.example:8081/ready` succeeds.

## Web host

```bash
stack=python
bash scripts/build.sh "$stack" web
APP_URL=http://app.lab.example:8081 BIND_HOST=10.20.0.11 PORT=8080 \
  bash scripts/serve.sh "$stack" web
```

Visit http://web.lab.example:8080 with a test browser. The web process only needs the application URL. The browser sends requests to its own origin. No database credentials belong on the web server.

## Process supervision

The launchers stay in the foreground. To use systemd, put the checkout under `/opt/relay` and build each tier as its service account. Here is a Python application unit. Replace the account and location as needed. Put only the application's environment settings in a root-owned mode 0600 file outside the checkout. Use one `NAME=value` per line, with no shell commands or `export` statements.

```ini
[Unit]
Description=Relay Python application
Wants=network-online.target
After=network-online.target

[Service]
User=relay
WorkingDirectory=/opt/relay
EnvironmentFile=/etc/relay/python-app.env
ExecStart=/bin/bash /opt/relay/scripts/serve.sh python app
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

For the web unit, use `python web` and a separate environment file with only `APP_URL`, `BIND_HOST` and `PORT`. For the other stacks, substitute `dotnet` or `java` in the build, launch and unit commands. The launchers expect system-wide runtime commands on the service account's PATH.

## Checks and troubleshooting

- Both processes expose `GET /live` for process health and `GET /ready` for downstream availability. A successful readiness request returns HTTP 200. A downstream outage should return 503.
- If the web check fails, check the application's readiness from the web host. If that fails, verify the application can reach PostgreSQL and read the schema with its own role. The application log omits database passwords.
- Native demo ports differ from the per-server defaults. Check the [port table](../README.md) for the demo.
- To run a demo on a remote Linux VM and browse from your laptop, forward only the demo web port, for example `ssh -N -L 8103:127.0.0.1:8103 user@lab-host`. Then use http://127.0.0.1:8103 locally.

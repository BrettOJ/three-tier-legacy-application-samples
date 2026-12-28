# Relay · three-tier Linux samples

Run the same facilities work order desk in .NET, Java and Python. Each implementation starts as a traditional Linux application. A server-rendered web front end calls a separate HTTP application that owns the business rules and reads and writes a PostgreSQL database. Use one stack at a time or run all three side by side.

| Stack | Web front end | Application layer | Database |
| --- | --- | --- | --- |
| .NET 10 | [ASP.NET Core MVC and Razor](dotnet/web) | [Minimal API and Npgsql](dotnet/app) | [PostgreSQL schema and seed](dotnet/database/init.sql) |
| Java 21 | [Spring MVC and Thymeleaf](java/web) | [Spring Boot and JDBC](java/app) | [PostgreSQL schema and seed](java/database/init.sql) |
| Python 3.12 | [Flask and Jinja](python/web) | [Flask and psycopg](python/app) | [PostgreSQL schema and seed](python/database/init.sql) |

The legacy characteristics are the deployment model, server rendering, synchronous HTTP calls and direct SQL access. The runtimes support the [modernization toolkit](https://github.com/BrettOJ/application-modernization). Each service builds from its own folder, with no shared source required at build time. The browser never needs database credentials or access to the application host.

## First run on Ubuntu 24.04

Use an ordinary user on a test server. These samples have no authentication. Keep them isolated and use synthetic data.

```bash
sudo apt-get update
sudo apt-get install -y git curl postgresql postgresql-client libpq-dev python3 python3-venv
git clone https://github.com/BrettOJ/three-tier-legacy-application-samples.git
cd three-tier-legacy-application-samples
# When testing an unmerged pull request, switch to its branch here.
bash scripts/demo.sh python
```

Open [the Python desk](http://127.0.0.1:8103). Select **New order**, enter a task and location, then choose **Create order**. Use **Start work**, **Complete** and **Reopen** to move the order through its lifecycle. Try the status filters and search by location. Seven synthetic orders are included.

For Java install JDK 21 and Maven, for example `sudo apt-get install -y openjdk-21-jdk maven`. For .NET install the .NET 10 SDK. Verify the selected runtime with `mvn -version` or `dotnet --list-sdks`. Each command below runs in the foreground. Use separate terminals for concurrent demos.

| Command | Web URL | Application port | PostgreSQL port |
| --- | --- | --- | --- |
| `bash scripts/demo.sh python` | http://127.0.0.1:8103 | 8203 | 55433 |
| `bash scripts/demo.sh java` | http://127.0.0.1:8102 | 8202 | 55432 |
| `bash scripts/demo.sh dotnet` | http://127.0.0.1:8101 | 8201 | 55431 |

The launcher builds the two services, starts an isolated PostgreSQL instance, applies the schema, generates a temporary application password and checks both services. It binds only to loopback. Press **Ctrl+C** to stop the three processes. Start again to see your changes under `.lab/<stack>/postgres`. Each stack has independent data. No Docker daemon is required for this demo.

On a remote VM, forward the web port with `ssh -N -L 8103:127.0.0.1:8103 user@lab-host`. For a full installation, see [running the tiers on separate Linux servers](docs/linux.md), including role grants and a systemd example.

## Test a modernization

1. Establish a baseline with `bash scripts/demo.sh python --test`. Substitute `java` and `dotnet` to run the other suites. Each test gets a disposable PostgreSQL database.
2. In **Actions → Linux samples and modernization previews**, open a successful run. Inspect the separate `relay-python-app` and `relay-python-web` artifacts first. Each includes an assessment, Dockerfile, Helm chart and Flux HelmRelease preview.
3. Compare the **Linux** checks with the **Generated images** checks. The latter build the exact preview recipes and exercise the same HTTP contract on Linux AMD64 and ARM64. The workflow never publishes images or deploys to a cluster.
4. Follow the [modernization guide](docs/modernization.md) to run the toolkit locally or use [the six example catalog entries](catalog.example.json). The database remains a separate stateful dependency.

## What the checks cover

- [HTTP and PostgreSQL](tests/smoke.py) tests validation, safe HTML output, a pair of concurrent updates, all three status transitions and the web assets. Native runs also restart the web and application processes, reapply the seed script and simulate an unavailable database.
- [Browser checks](tests/browser.py) drive Chrome at desktop and mobile widths in the native Linux jobs. To include them locally, install Google Chrome and Playwright for Python in your test environment, then use `RELAY_BROWSER=1 bash scripts/demo.sh python --test`.
- [Container tests](tests/images.sh) use a private Docker network, a disposable PostgreSQL instance and the generated non-root images. [The workflow](.github/workflows/checks.yml) also checks the three copies of the web assets and SQL for drift.

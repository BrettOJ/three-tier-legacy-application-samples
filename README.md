# Relay work orders

Three Linux implementations of a facilities maintenance desk. Create, search, start, complete and reopen work orders. Each browser talks only to the web server. The web server renders HTML and calls the application over HTTP. Only the application connects to PostgreSQL.

| Stack | Web | Application | Database | Demo |
| --- | --- | --- | --- | --- |
| .NET 10 | [ASP.NET Core MVC](dotnet/web) | [Minimal API and Npgsql](dotnet/app) | [PostgreSQL](dotnet/database/init.sql) | http://127.0.0.1:8101 |
| Java 21 | [Spring MVC and Thymeleaf](java/web) | [Spring Boot and JDBC](java/app) | [PostgreSQL](java/database/init.sql) | http://127.0.0.1:8102 |
| Python 3.12 | [Flask and Jinja](python/web) | [Flask and psycopg](python/app) | [PostgreSQL](python/database/init.sql) | http://127.0.0.1:8103 |

## Run a demo

On Linux install Bash, curl, PostgreSQL server and client tools, Python 3.12 with venv and the SDK for the selected stack. Run one of the following commands as a non-root user from the repository root.

```bash
bash scripts/demo.sh python
bash scripts/demo.sh java
bash scripts/demo.sh dotnet
```

Press Ctrl+C to stop. Each demo has its own data directory under `.lab/`. Append `--test` to use a disposable database and run HTTP tests. These samples are unauthenticated labs for synthetic data. Keep them on loopback or a protected test network.

## Preview the migration

[Checks](.github/workflows/checks.yml) runs the Linux tests and calls [application-modernization](https://github.com/BrettOJ/application-modernization) once for each of the six service directories in [catalog.example.json](catalog.example.json). The previews do not publish images or deploy. Keep PostgreSQL outside the stateless workload pipeline.

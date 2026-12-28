# Comparing a native application with its generated images

Start with `python/app` and `python/web`. They are two independently deployable units of one application. Repeat with the other two stacks to exercise Maven, JVM, NuGet and .NET build paths.

| Stack | Web service | Application service | Stateful dependency |
| --- | --- | --- | --- |
| Python | `relay-python-web` | `relay-python-app` | `python/database/init.sql` |
| Java | `relay-java-web` | `relay-java-app` | `java/database/init.sql` |
| .NET | `relay-dotnet-web` | `relay-dotnet-app` | `dotnet/database/init.sql` |

## Use GitHub Actions

The [checks workflow](../.github/workflows/checks.yml) runs for pull requests and supports a manual run once it is on the default branch. No GitHub secrets, registry access tokens or cluster credentials are required.

1. The native jobs run each stack on Ubuntu, drive Chrome, restart the services, and check that stopping the database makes both readiness probes fail while liveness stays healthy.
2. Six preview jobs call the [pinned reusable workflow](https://github.com/BrettOJ/application-modernization/blob/7d4493e318f062f523c8742ad818362c44dd7f3f/.github/workflows/modernize.yml) with `publish: false`. Each service has a `modernize.json` and one root manifest. The assessor generates the Dockerfile. There are no prebuilt Dockerfiles in the application directories.
3. Each image job downloads a web and application artifact from the same run, builds the two images on a native AMD64 or ARM64 runner, checks UID and GID 10001 and runs the HTTP tests against PostgreSQL. The test removes its containers, network and locally tagged images when it finishes.

Expect **preview** for six services. Each descriptor starts with `reviewed: false`. The application layers read `DB_PASSWORD` from the environment and may trigger a credential-like configuration advisory. Inspect the referenced code and keep the value out of Git and the build context. The database signal represents a real external dependency.

## Run a local preview

These Bash commands assume Node.js 24 and the samples repository as the working directory. Use a fresh checkout of the toolkit next to it. If you already have one, use its path and verify the revision before comparing results.

```bash
git clone https://github.com/BrettOJ/application-modernization.git ../application-modernization
git -C ../application-modernization checkout --detach 7d4493e318f062f523c8742ad818362c44dd7f3f

stack=python
for tier in app web; do
  node ../application-modernization/bin/modernize.cjs assess . "$stack/$tier" "out/relay-$stack-$tier"
  cat "out/relay-$stack-$tier/assessment.md"
  cat "out/relay-$stack-$tier/Dockerfile"
done
```

On a Linux host with Docker, curl and Python 3 you can then run the same image check against those files. It uses the host's CPU architecture. Use a clean source checkout and only build reviewed inputs.

```bash
bash tests/images.sh "$stack" out
```

The generated HelmRelease uses a placeholder digest. Never sync a preview to Flux.

## Portfolio inventory and a later deployment

[The catalog example](../catalog.example.json) uses one entry per service. Merge the samples to the default branch before running an inventory that reads that branch. The fixed sample scope in the [catalog workflow](https://github.com/BrettOJ/application-catalog) does not read extra entries. For a real inventory, add the entries to the private catalog's existing array and use the catalog scope. Do not use a stack folder or database folder as a service directory.

For a future approved pilot, provision PostgreSQL independently, apply the schema once and configure the application before the web service. The toolkit reads environment settings from `settings/local/<service-name>.json` in GitOps. Its `envSecret` setting names a Secret in that release's target namespace. Keep real secret values outside Git.

| Example target namespace | Runtime configuration |
| --- | --- |
| `app-relay-python-app` | `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` and `DB_PASSWORD` for a limited PostgreSQL login |
| `app-relay-python-web` | `APP_URL=http://relay-python-app.app-relay-python-app.svc.cluster.local:8081` for the default Kubernetes DNS suffix |

The toolkit sets `PORT` to 8080 on web and 8081 on app. The generated images bind to all interfaces by default. The native launcher overrides `BIND_HOST` for loopback. Keep the application and database internal. Use separate image names for web and app since both share the same Git commit. A production release needs owner review, identity, transport protection, resource tuning, database backups and the toolkit's separate publishing controls.

## HTTP contract

| Request | Result |
| --- | --- |
| Web `GET /` | Server-rendered list in descending order number |
| App `GET /orders` | JSON array with id, title, location, priority, status and version |
| Both `POST /orders` | JSON with title (3–120 characters), location (1–60) and priority (High, Medium or Low). Returns 201. |
| Both `POST /orders/{id}/advance` | JSON with the current integer version. Returns 200 for New → In progress → Completed → New. Missing order returns 404 and stale version returns 409. |
| Both `GET /live` and `GET /ready` | Liveness checks the process. Readiness checks the dependency chain through the database. |

The application returns the saved record for successful writes. The web layer returns just the status and refreshes the rendered list. Invalid order fields return 400. Writes use parameterized SQL. Each transition tests and increments the version in a single update, so two concurrent clicks cannot advance an order twice.

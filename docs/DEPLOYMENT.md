# Deploying the API to Azure

Every deploy runs from GitHub Actions. Nobody uploads a ZIP by hand. [WORKFLOW.md](WORKFLOW.md) has the full steps, approvals and rollback.

| Environment | URL | Deployed by |
| --- | --- | --- |
| Dev | https://fitplan-api-dev.azurewebsites.net | Every merge into `develop`, through `deploy-dev.yml` |
| Production | https://fitplan-api-eyad.azurewebsites.net | Every merge into `main`, through `deploy-prod.yml`, after your approval |

Subscription: Azure for Students. Region: UAE North.

## Resources

| Resource | Dev (`fitplan-dev-rg`) | Production (`fitplan-rg`) |
| --- | --- | --- |
| App Service plan | `fitplan-plan-dev`, F1 Linux (free) | `fitplan-plan`, F1 Linux (free) |
| Web app | `fitplan-api-dev`, .NET 10 | `fitplan-api-eyad`, .NET 10 |
| SQL server | `fitplan-sql-eyad-dev`, Microsoft Entra authentication only | `fitplan-sql-eyad`, Microsoft Entra authentication only |
| Database | `FitPlanDb-dev`, free offer | `FitPlanDb`, Basic (5 DTU, 2 GB) since 2026-12-05 |
| Deploy identity | `fitplan-gh-dev` | `fitplan-gh-prod` |

Dev is serverless and pauses when idle or when the monthly free limit is used up. Production moved to Basic (about $6.46 a month) before the App Store submission, so it never sleeps and has no monthly quota. Because it never sleeps, the Production API drops a stuck database login after 10 seconds and tries again; the other environments wait 60 seconds for a paused database. Its limit is the 2 GB size.

## Settings (in Azure, not in the code)

- **Connection string:** `FitPlanDb`. Both apps sign in with their managed identity (`Authentication=Active Directory Managed Identity`), as a database user with only `db_datareader` and `db_datawriter`. No password is stored.
- **App settings:**
  - `Jwt__Key`
  - `ASPNETCORE_ENVIRONMENT`: `Dev` or `Production`
  - `Uploads__Root=/home/data/uploads`: profile pictures are saved here so they survive deploys.
  - `Exercises__CacheFile=/home/data/cache/exercises.json`: the exercise list is saved here, so an app that restarts after sleeping doesn't wake the database to read it again. Without it the list is kept in memory only.
  - `Email__ResendApiKey` (secret) and `Email__From` (for example `FitPlan <no-reply@your-domain>`): sign-up, password reset and email change codes go through Resend. `Email__ReplyTo` is optional: where replies to those emails go. Without the key the API refuses to start, except in `Development`, where emails go to the log.
  - `Telegram__BotToken` (secret) and `Telegram__ChatId`: each problem report from the app is sent to the owner's Telegram chat. Without them the API still starts and reports are only saved in the database.
  - `Exercises:HiddenBodyParts` is set in `appsettings.json` to `cardio`. Those exercises are left out of the library, search and filter chips, but they still load by ID, so old plans and history show them. No data is deleted. To show them again, set `Exercises__HiddenBodyParts__0` to an empty value in Azure.

Secret values live **only** in the Azure settings and in a local file outside the repository. Never commit them. The deploy identities can't read them.

## Deploying a new version

1. Merge a pull request into `develop`. Dev deploys by itself and runs its checks.
2. Open a release pull request from `develop` to `main` and merge it with a merge commit.
3. Approve the waiting run at the `production` environment, after the checks in [Before you approve](WORKFLOW.md#before-you-approve).

Each run builds the API with its commit, deploys it as a package, waits until `/health/live` reports that commit, then checks a few endpoints. Before a release, follow [Keeping released apps working](WORKFLOW.md#keeping-released-apps-working).

## Migrations

- **Dev:** apply them with `FitPlan.Migrator`, as in [Applying a migration to Dev](WORKFLOW.md#applying-a-migration-to-dev). The Dev deploy waits for your confirmation when migrations change.
- **Production:** apply them with `FitPlan.Migrator --target prod`, as in [Applying a migration to Production](WORKFLOW.md#applying-a-migration-to-production), before you approve the deploy. The Production deploy warns when migrations change.

Don't run migration scripts against Production any other way.

## Backups and recovery

See [RECOVERY.md](RECOVERY.md).

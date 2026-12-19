# Online demo on AWS

The online demo is the same `docker compose` stack as on a laptop, on one small server
in AWS. GitHub Actions ships every green commit of `main` to it.

```
visitor --https--> CloudFront --http--> EC2 server (Amazon Linux 2023, Docker)
                                          proxy :80        passes Advent Desk only (nginx.conf)
                                          webgateway       InterSystems Web Gateway
                                          sco              SCO + Advent Desk, data in a Docker volume
GitHub Actions --(role, no stored keys)--> S3 (release archive) + Systems Manager (runs the deploy on the server)
CloudWatch Synthetics --every hour--> the https address, as a visitor; two failures in a row are an email
```

One server is enough: IRIS serves the web interface and the API from the same
container, so there is nothing to split. CloudFront is there for one reason, an
`https://` address without buying a domain name. It caches nothing. A name of your
own can be put in front of it, see [Own domain](#own-domain).

| File | What it is |
|---|---|
| [stack.yml](stack.yml) | CloudFormation template: network, server, CloudFront, the role for GitHub Actions, the hourly check and its alarm |
| [docker-compose.demo.yml](docker-compose.demo.yml) | what the demo adds to `docker-compose.yml`: the proxy, ports closed to the outside |
| [nginx.conf](nginx.conf) | the list of paths the demo lets through |
| [server-deploy.sh](server-deploy.sh) | runs on the server: installs Docker the first time, updates the stack, checks it |
| [demo-check.sh](demo-check.sh) | looks at the demo from the outside, after a deploy or by hand |
| [test-proxy.sh](test-proxy.sh) | checks the list of paths without SCO (runs in the `tests` workflow) |
| [../../.github/workflows/deploy.yml](../../.github/workflows/deploy.yml) | deploys after the tests of `main` pass, or by hand |

## Set it up, once

You need an AWS account and a user that may create IAM roles (an administrator).

1. **Create the stack.** AWS Console, pick a region at the top right (for example
   N. Virginia, `us-east-1`), then CloudFormation, Create stack, With new resources.
   Choose "Upload a template file" and upload `deploy/aws/stack.yml`.
   Stack name: `advent-desk-demo` (lowercase letters, digits and dashes). Put your
   address into `AlertEmail`: that is where the hourly check writes when the demo is
   down. Put the id of the CloudFront prefix list into `CloudFrontPrefixListId`, so
   that only CloudFront reaches the server: in another tab open VPC, Managed prefix
   lists, and copy the id (`pl-...`) of `com.amazonaws.global.cloudfront.origin-facing`.
   The id differs from region to region. Leave the other parameters as they are,
   unless IAM, Identity providers already lists `token.actions.githubusercontent.com`:
   then set `CreateGitHubOidcProvider` to `false`. On the last page tick "I acknowledge that
   AWS CloudFormation might create IAM resources" and submit. It takes about
   10 minutes, CloudFront is the slow part. AWS sends `AlertEmail` a message
   "AWS Notification - Subscription Confirmation": open the link in it.
2. **Copy two values to GitHub.** Open the Outputs tab of the stack. In the GitHub
   repository: Settings, Secrets and variables, Actions:

   | Name | Kind | Value |
   |---|---|---|
   | `AWS_ROLE_ARN` | secret (tab Secrets) | output `DeployRoleArn` |
   | `AWS_REGION` | variable (tab Variables) | output `Region` |

   The role is a secret because its address holds the number of the AWS account,
   and the log of a workflow shows a variable as it is. The deploy workflow stars
   out the account number, the id of the server, its address and the name of the
   bucket. That matters once the repository is public: so are its workflow logs.

3. **Deploy.** GitHub, Actions, workflow `deploy`, Run workflow (branch `main`).
   The first run takes 15 to 20 minutes: the server installs Docker, pulls the SCO
   image (6.5 GB), loads the contest dataset and writes the days since December 11.
   The address of the demo is in the summary of the run, and in the output `DemoUrl`
   of the stack.

No AWS keys are stored in GitHub. AWS trusts a short-lived token that GitHub signs
for workflows of this repository on `main`, and the role behind it can do four
things: read the outputs of this stack, upload a release, store the settings of
the demo (its account, the key of the AI summary, the Telegram channel of the
alerts, the keys of the truck map), run a command on this one server.

Optional settings in GitHub (Settings, Secrets and variables, Actions):

| Name | Kind | What for |
|---|---|---|
| `DEMO_PASSWORD` | secret | password of the application account on the demo. Letters, digits, `.`, `-`, `_`. Without it the demo uses the account of `.env.example` |
| `DEMO_USER` | variable | name of the application account, `sam` by default |
| `ANTHROPIC_API_KEY` | secret | key of the Anthropic API for the AI summary. Without it the summary is written from a template |
| `ADVENT_DESK_TELEGRAM_TOKEN` | secret | token of the Telegram bot that writes the alerts of the demo. Without it, or without the chat, the channel is off |
| `ADVENT_DESK_TELEGRAM_CHAT_ID` | variable | where the bot writes: the number of a chat, or a public channel as `@name`. The bot has to be an administrator of the channel with the right to post |
| `BACKEND_GOOGLE_MAPS_API_KEY` | secret | key of the Google Maps Platform for the server: it asks the Routes API for the roads of the truck map. Without it the ways are great-circle arcs |
| `FRONTEND_GOOGLE_MAPS_API_KEY` | secret | key for the Maps JavaScript API in the browser. The desk hands it to its screen, so it is public by design and never the same key as the server one. Without it the screen says that the map has no key |
| `AWS_STACK_NAME` | variable | if the stack is not called `advent-desk-demo` |

Each of them travels as the password does: the deploy stores it in Parameter Store
under `/<stack>/` (the secrets encrypted), the server reads it with its own role and
writes it into its `.env`, which is rewritten on every deploy. A value that is not
set is stored as `none` and leaves its feature off; no secret is in a command sent
to the server or in a log. To change one, change it in GitHub and deploy again.

### The alerts of the demo in Telegram

With the token and the chat the demo writes its alerts to that chat ([docs/documentation.md](../../docs/documentation.md),
"Telegram"). The server always sets `ADVENT_DESK_ALERTS_LOCKED=1`: the account of
the demo is public, so no visitor switches a channel off, and a channel sends six
test messages in an hour at most. The links in a message lead to the address of the
demo (`ADVENT_DESK_PUBLIC_URL`, from the output `DemoUrl`). After a deploy, sign in
to the demo, open Alerts and press "Send a test" on the Telegram card.

### The keys of the truck map

Two keys of one Google Cloud project ([docs/documentation.md](../../docs/documentation.md), "Roads from Google Maps"). Restrict
each in the Google Cloud console (APIs & Services, Credentials), or anyone who finds
it can spend the quota:

| Key | API restriction | Application restriction |
|---|---|---|
| `BACKEND_GOOGLE_MAPS_API_KEY` | Routes API only | IP addresses: the address of the server, the output `ServerAddress` of the stack |
| `FRONTEND_GOOGLE_MAPS_API_KEY` | Maps JavaScript API only | Websites: the address of the demo with `/*` (the output `DemoUrl`), its `cloudfront.net` name with `/*` (the output `CloudFrontDomainName`), and the address of a local stack with its port, as `http://localhost:52773/*` |

The server key works from the server only, so a local stack with that key gets
`403` from Google and draws arcs: use a key of your own there, or add your address
to the restriction for the time of a test. The desk asks for a road once for a pair
of places and keeps it for 29 days, 30 requests a day at most
(`ADVENT_DESK_GOOGLE_ROUTES_DAILY`), so the demo stays far inside the free quota.

## Own domain

The demo can answer on a name of your own next to its `cloudfront.net` address. The
stack takes two parameters for it and leaves DNS to you.

- `DomainName`: the name, for example `advent-desk.sandbox.banksia.global`.
- `CertificateArn`: the certificate for that name in AWS Certificate Manager. It has
  to be in N. Virginia (`us-east-1`), whatever the region of the stack: CloudFront
  takes certificates from there only. Copy the ARN from Certificate Manager (region
  `us-east-1`, the certificate, ARN), or, when the certificate is attached to the
  distribution already, from CloudFront, the distribution, General, Custom SSL
  certificate.
- The DNS record is not part of the stack. It is an alias record of the name to the
  `cloudfront.net` name of the demo, which is the output `CloudFrontDomainName`. For
  this demo the record is in the Route 53 zone `sandbox.banksia.global` and stays as
  it is.

With both parameters set, the output `DemoUrl`, the check after a deploy and the
hourly check use the own domain. The `cloudfront.net` address keeps working. Visitors
need TLS 1.2 or newer (security policy `TLSv1.2_2025`).

The domain of this demo was first attached by hand, in the CloudFront console. The
template has to know it too: an update of the stack that touches the distribution
sets it to what the template says, and a name the template does not know is gone.
To put it on record:

1. CloudFormation, the stack, Stack actions, Detect drift, then View drift results.
   It lists what was changed by hand since the stack was last updated. Expect the
   distribution, with its alternate domain name and its certificate.
2. Update stack, Make a direct update, Replace existing template, upload
   `deploy/aws/stack.yml`. Fill in `DomainName` and `CertificateArn`, and make sure
   `ImageId` names the image the server runs on, see
   [Updating the stack](#updating-the-stack). Leave the other parameters as they
   are.
3. Before you submit, look at the preview of the changes on the last page. Only
   the distribution (`Distribution`) and the hourly check (`DemoCheck`) are expected
   there. If the server (`Instance`) is listed, stop: see
   [Updating the stack](#updating-the-stack).
4. Submit. CloudFront takes a few minutes. The demo answers the whole time, and the
   next `deploy` checks it on the own domain.

This demo went through these steps on December 11, 2026.

## Day to day

- **A push to `main`** runs `tests`. When they pass, `deploy` ships that commit: the
  server copies the release over the old one, rebuilds the web interface and
  loads the classes into the running SCO. Data stays, the demo is not restarted.
- **By hand:** Actions, `deploy`, Run workflow. Tick "Wipe the data" to start from
  the contest dataset again, for example after visitors wrote off every expired
  lot. The daily feed writes the days since December 11 again, the same ones.
- **Is it alive:** once an hour CloudWatch Synthetics looks at the demo from the
  outside: the page opens, the API answers for the application account, the
  application date is today and the nightly feed has written it, the Management
  Portal is closed. Two failed checks in a row raise the alarm
  `advent-desk-demo-DemoAlarm-...`, and the alarm writes to `AlertEmail`, and again
  when the demo is back. Every run with its log: CloudWatch, Application Signals,
  Synthetics Canaries, `advent-desk-demo`. The same check by hand:
  `deploy/aws/demo-check.sh https://dxxxxxxxxxxxxx.cloudfront.net`.
- **Before the first deploy** there is no demo to look at, so the alarm is raised
  soon after the stack is created, and writes once if the subscription is already
  confirmed. It clears by itself after the first deploy.

## What a visitor can reach

The Web Gateway serves everything IRIS has. The proxy in front of it
([nginx.conf](nginx.conf)) lets through:

- `/advent-desk/` the web interface, and `/api/advent-desk/` its API. Two addresses
  under it ask for no account: the door of the suppliers
  (`/api/advent-desk/supplier/v1/reply/{token}`) and what the sign-in screen asks
  (`/api/advent-desk/public/v1/welcome`), which shows the account of the demo only
  while it is the published one of `.env.example`
  ([`AdventDesk.API.Public`](../../src/AdventDesk/API/Public.cls))
- under `/advent-desk/` two classes of IRIS and no other: the sign-in page and the
  WebSocket of the events (`AdventDesk.Events.Session.cls`,
  `AdventDesk.Events.Socket.cls`). CloudFront passes a WebSocket on as it is.
  Without a sign-in the proxy answers both with 401 itself (the page without
  `Authorization`, the socket without a cookie): IRIS would answer 200 with its
  login page.
- `GET /api/SC/scbi/v1/kpi/definitions` and `/kpi/values`: the SCO Business KPIs
  behind the Today screen, read only
- `/mailbox/`: the mailbox of the alerts by e-mail (Mailpit), for the account of the
  demo, `GET` only

Everything else answers 404: the Management Portal, the other SCO APIs (the ones
that write data among them), `/api/atelier`, the cubes API. The IRIS superserver
port is not open at all, and neither is SSH.

From CloudFront to the server the requests travel over plain http. With the stack
parameter `CloudFrontPrefixListId` port 80 of the server answers to CloudFront
only, so the `https://` address is the one way in. Without it the server also
answers on its own address: the deploy workflow says so in a warning.

The application account is the one a visitor signs in with, so its password is
public by design. Through the proxy it can do what the web interface can: read, and
write off expired lots.

## Getting into the server

Through AWS Systems Manager, no SSH keys: AWS Console, EC2, Instances, select
`advent-desk-demo`, Connect, Session Manager. Then:

```bash
sudo -i
cd /opt/advent-desk
docker compose ps
docker compose exec sco tail -n 40 /durable/advent-desk/install.log
cat /var/log/advent-desk-deploy.log      # the last deploy, in full
scripts/smoke-test.sh
```

The Management Portal of the demo from your own machine (needs the AWS CLI and its
Session Manager plugin): forward the port, then open
http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC

```bash
aws ssm start-session --target <InstanceId> \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["52773"],"localPortNumber":["52773"]}'
```

SCO Workbench is not part of the demo. To look at it on the server, run
`scripts/workbench.sh` there and forward port 3000 the same way. The server has
8 GB of memory and 4 GB of swap for its build.

## Cost, and switching it off

In `us-east-1`, at list prices: the server (`t3.large`) is about $61 a month,
its disk $3, its public address $4, the hourly check and its alarm $1. CloudFront,
S3 and Systems Manager stay within cents at demo traffic. About $69 a month, $2.30
a day. With `t3.medium` (4 GB, enough for the stack without Workbench) about $38
a month.

- **Pause:** EC2, Instances, Stop instance. The disk and the address are still
  billed (about $7 a month). After Start the stack comes up by itself and the feed
  writes the days it missed. While the server is stopped the hourly check fails
  and the alarm writes once.
- **Remove:** S3, empty the bucket whose name starts with `advent-desk-demo-`, then
  CloudFormation, delete the stack. What stays and can be deleted by hand: the
  parameters under `/advent-desk-demo/` in Systems Manager, Parameter Store (the
  account of the demo, the key of the AI summary and the image of the server), and
  the log group
  `/aws/lambda/cwsyn-advent-desk-demo-...` in CloudWatch.

## Updating the stack

To change a parameter of a stack that exists, or to give it a newer template:
CloudFormation, the stack, Update stack, Make a direct update, Replace existing
template, upload `deploy/aws/stack.yml`, change the parameters, submit. Two things
come first, every time.

**Keep the server.** The parameter `ImageId` is not an image but the name of a
Systems Manager parameter that holds one. Its default is a public parameter of AWS,
"the latest Amazon Linux 2023", and CloudFormation looks the name up again on every
update of the stack. When AWS has published a newer image since, the update replaces
the server with a new one, whatever you meant to change. So create the stack with
the default, and before its first update give it a parameter of its own, which
holds the image the server runs on:

1. Find the image: CloudFormation, the stack, Parameters, the row `ImageId`, column
   "Resolved value" (`ami-...`). Or EC2, Instances, the server, Details, AMI ID.
2. Systems Manager, Parameter Store, in the region of the stack, Create parameter:
   name `/<stack name>/server-image`, tier Standard, type String, data type `text`,
   and the image as the value.
3. In Update stack put that name into `ImageId`, in place of the path that starts
   with `/aws/service/`. From then on the value stays, and the server with it.

The parameter is made by hand and is not part of the stack: an update leaves it
alone, and it stays behind when the stack is deleted.

For this demo it is done: `ImageId` is `/advent-desk-demo/server-image`. Leave it
there on every update.

**Read the preview** of the changes on the last page before you submit. It lists
every resource the update touches. If the server (`Instance`) is there with
Replacement "True", cancel: `ImageId` names another image than the one the server
runs on. The address (`ElasticIp`) and the role of GitHub Actions (`DeployRole`)
are listed with it, because both refer to the server.

A server that is replaced comes back empty: its disk goes with it. The address of
the demo stays, but the demo is down until `deploy` has run, as long as the first
time, and what visitors changed in the demo is lost: lots written off, issues
raised and resolved, settings.

To move to a newer Amazon Linux on purpose, put the new image into the parameter in
Parameter Store, or the path that starts with `/aws/service/` back into `ImageId`
(it is the default in `stack.yml`). Then update the stack. That is a new empty
server, at the cost above: run `deploy` afterwards, and write the image it runs on
into the parameter again.

A change of `CloudFrontPrefixListId` touches the firewall rule only, and a change of
`DomainName` or `CertificateArn` the distribution and the hourly check.

## Good to know

- The server installs the commit that passed the tests, from an archive in S3. It
  never talks to GitHub for the code, so the repository can stay private.
- The data lives in the Docker volume `sco-durable` on the disk of the server. If
  the server is lost, deploy again: the dataset is loaded and the feed writes every
  day since December 11 again, the same as before. Only write-offs are not repeated.
- The hourly check runs on a CloudWatch Synthetics runtime (`CanaryRuntime`,
  `syn-python-selenium-14.0`). AWS retires old runtimes: if creating the stack fails
  on `DemoCheck` for that reason, put the newest `syn-python-selenium` version into
  the parameter. The check itself is plain Python in `stack.yml`, no browser.
- The key of the AI summary is stored encrypted in Parameter Store and in
  `/opt/advent-desk/.env` on the server, which only root can read. It is in no
  log. Every visitor of the demo can ask for a summary, so give the demo a key of
  its own with a spend limit, and take the secret away (then deploy) to switch the
  model off.
- The first deploy needs the server to be registered with Systems Manager, which
  takes a few minutes after it starts. Creating the stack takes longer than that.

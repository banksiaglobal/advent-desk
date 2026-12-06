GET /scdata/v1/backend-version answers 500 (SQLCODE -99) for every SCO role, so SCO Workbench cannot be used with a business user

## Summary

`GET /api/SC/scdata/v1/backend-version` is documented as "Returns the version of the
backend. (requires SC_Data_API:READ)". A user who holds that resource through the
role `SC_SC_Business_User` gets 500 instead of the version, because the endpoint reads
the table `SC_Core.Version` and no SCO role has the SELECT privilege on it. Only a
user with `%All` gets an answer.

SCO Workbench 1.1.0 calls this endpoint as its setup check ("preflight"). With a
business user in its `.env` it stays on the setup page with "HTTP 500", although every
other call it makes (KPI API, cubes, data API) works for that user. The only way to
open Workbench is then a superuser account, which is not what one wants to hand to
an analyst.

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 Build 234U, ARM64 container, Docker Desktop on macOS), InterSystems Web
Gateway in front of it as in
https://github.com/intersystems-community/sco-community-setup-example.
SCO Workbench 1.1.0 (https://github.com/intersystems-community/sco-workbench).

The HTTP answers below were taken on an instance that also has our application
installed (it creates the user). The privilege check of step 4 was run on the plain image.

## Steps to reproduce

1. Start SCO and the Web Gateway (`docker compose up -d` in sco-community-setup-example).
2. In the Management Portal create a user, for example `sam`, with a password and the
   single role `SC_SC_Business_User`.
3. Call the endpoint as that user:

   ```bash
   curl -i -u sam:<password> http://localhost:52773/api/SC/scdata/v1/backend-version
   ```

4. Check the privilege of the SCO roles in a terminal (`iris session IRIS -U SC`),
   on a plain image, nothing else installed:

   ```objectscript
   for r="SC_SC_Business_User","SC_SC_API_RO","SC_SC_API_CRUD","SC_SC_API_Analytics","SC_SC_Data_Analyst","SC_SC_Data_Architect","SC_SC_Developer","SC_SC_Sys_Admin","SC_SC_DevOps_User" { write r,": ",$SYSTEM.SQL.Security.CheckPrivilege(r,1,"SC_Core.Version","s"),! }
   ```

5. Put the same user into the `.env` of SCO Workbench (`SCO_USER`, `SCO_PASSWORD`) and open Workbench.

## Actual result

Step 3: HTTP 500 with

```json
{
	"errors":[ {
			"code":5540,
			"domain":"%ObjectErrors",
			"error":"ERROR #5540: SQLCODE: -99 Message: User sam is not privileged for the operation",
			"id":"SQLCode",
			"params":[-99,"User sam is not privileged for the operation"
			]
		}
	],
	"summary":"ERROR #5540: SQLCODE: -99 Message: User sam is not privileged for the operation"
}
```

Step 4: every role answers 0, while for example
`$SYSTEM.SQL.Security.CheckPrivilege("SC_SC_Business_User",1,"SC_Data.SalesShipment","s")`
answers 1. The role itself has the resource the documentation asks for:
`%DB_SC:RW, %DeepSee_Portal:U, %Service_SQL:U, SC_BI_API:RWU, SC_Data_API:R, ...`.

Step 5: Workbench's `GET /api/preflight` answers

```json
{"minimumVersion":"1.7.3","endpoint":"http://host.docker.internal:52773/api/SC/scdata/v1/backend-version","namespace":"SC","user":"sam","ok":false,"reason":"http-error","detail":"HTTP 500"}
```

## Expected result

`GET /backend-version` answers 200 with `1.7.3` for any user who has
`SC_Data_API:READ`, as documented. Either the SCO roles get SELECT on
`SC_Core.Version`, or the endpoint reads the version without needing an SQL
privilege of the caller. The same probably holds for `/package-versions` and
`/package-version-history`, which read the same table (not tested).

## Workaround

`GRANT SELECT ON SC_Core.Version TO sam`. After it the endpoint answers `1.7.3` and
Workbench opens with the business user. Our installer does this for its application user.

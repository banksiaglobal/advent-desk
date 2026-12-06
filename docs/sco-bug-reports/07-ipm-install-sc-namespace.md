IPM cannot be installed into the SC namespace of the SCO image: mappings left from an earlier IPM

## Summary

The SCO Community Edition image has no IPM (InterSystems Package Manager), but it was
built with one: `iris.cpf` still maps the routines `%IPM.*` of the namespaces `SC` and
`USER` to the IRISSYS database, and the `SC` namespace still holds the IPM records of
`isc-supply-chain` and `isc-supply-chain-ai-assistant`.

Because of the leftover routine mapping, the usual IPM installer run in the `SC`
namespace fails:

```
ERROR #5770: Object open failed because 'Name' key value of 'zpm' was not found
  > ERROR #6315: Errors reporting importing XML subelement in file '/tmp/.../module.xml' at line '3' offset '26', skipping this item.
IPM.Installer: Installation failed
```

After that the `zpm` command exists but no module can be loaded
(`zpm "load <folder>"` ends with the same error for the module being loaded).

A contest entry that wants the IPM bonus has to find out on its own that IPM must be
installed in `%SYS` on this image.

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 Build 234U, ARM64 container, Docker Desktop on macOS). Plain image, no
other code installed. IPM 0.10.11, the latest in the registry
pm.community.intersystems.com on 2026-12-06.

## Steps to reproduce

```bash
docker run -d --name sco-bugs containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
docker exec sco-bugs grep -n "IPM" /usr/irissys/iris.cpf
docker exec -it sco-bugs iris session IRIS -U SC
```

The installer command from the IPM documentation, in the `SC` namespace:

```objectscript
s r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" d r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "version"
zpm "list"
```

## Actual result

`iris.cpf` of the image:

```
[Map.%SYS]  Routine_%IPM.*=IRISSYS
[Map.%SYS]  Package_%IPM=IRISSYS
[Map.SC]    Routine_%IPM.*=IRISSYS
[Map.USER]  Routine_%IPM.*=IRISSYS
```

The installer compiles the `%IPM` classes and stops with the error above.
`zpm "version"` prints nothing. `zpm "list"` prints the two modules the image was
built from:

```
isc-supply-chain              1.7.3-202610011325
isc-supply-chain-ai-assistant 1.0.1-202609212145
```

What goes wrong inside: the installer puts the classes into the SC database (it adds
`Package_%IPM=SC`), their routines go to IRISSYS because of the old mapping, and the
embedded SQL of those classes is then compiled for the `%SYS` namespace, where the
tables do not exist. Running the lookup of `%IPM.StudioDocument.ModuleStream` by name
gives

```
SQLCODE=-30 Table '%IPM_STUDIODOCUMENT.MODULESTREAM' not found compiling embedded cached query from %IPM.StudioDocument.ModuleStream.CLS
```

so `NameExists("isc-supply-chain")` answers 0 although the index global has the entry.

## Expected result

Either the image comes with a working IPM (SCO is installed as IPM modules anyway), or
it has no IPM mappings left, so that the documented installer works in the `SC`
namespace.

## Workaround

Run the installer in the `%SYS` namespace, then `zpm "enable -map -globally"` there.
IPM 0.10.11 then works in `SC`, and `zpm "load"` installs a module.

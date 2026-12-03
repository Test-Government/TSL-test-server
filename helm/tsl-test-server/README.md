# tsl-test-server

Chart version 0.1.0-SNAPSHOT. Kubernetes >=1.25.0-0.

[TSL-test-server](https://github.com/Test-Government/TSL-test-server), which creates, signs and
serves trust lists for tests, on Kubernetes: a Deployment, a Service, a ServiceAccount, and the
server's configuration, templates and keystores as a Secret, ConfigMaps and a Secret. A test
tool: maintained on a best-effort basis, no support promise, never for production.

Licence: MIT, the licence of the repository this chart is part of.

## Before you install

- **An image.** A chart pulled from the registry runs the image it was published with, by tag
  and digest. A chart from a checkout has no default, because no tag follows the checkout: set
  `image.tag` (`sha-<short commit>` or a release version) and, better, `image.digest`. The
  chart refuses to render without one of them.
- **Decide the name of the Service.** A list of lists names where the other lists are, and by
  default that is the Service's own address (see [Addresses](#addresses-in-the-lists)). Set
  `fullnameOverride` when other configuration has to name it.
- **Without a configuration the server runs an example of the image**
  (`config.example`, `examples/v5-vs-v6.yml` of the repository): enough to see it work, signed
  with the repository's public example keys.

## Install

From the registry, with the image the chart was published with:

```sh
helm install tsl oci://ghcr.io/test-government/charts/tsl-test-server --version <version>
```

From a checkout, naming the image:

```sh
helm install tsl ./helm/tsl-test-server \
  --set image.tag=sha-<short> --set image.digest=sha256:<digest>
```

The Service has one port, `http` (8080 by default), and a list is at `/<serve-as>`. The install
notes print the address, and `helm test tsl` calls the server through the Service.

## Your own lists

The server is configured as the jar is: an `application.yml`
([README of the repository](https://github.com/Test-Government/TSL-test-server#configuring-the-application)),
templates and keystores. The chart carries all three and mounts them at fixed paths:

| Values | In the pod | Kept in |
|---|---|---|
| `config.content`, or `config.existingSecret` | `/etc/tsl/config/application.yml` | a Secret (it names keystore passwords) |
| `templates.files`, `templates.binaryFiles`, `templates.existingConfigMaps` | `/etc/tsl/templates/<file>` | one ConfigMap per file |
| `keystores.files`, `keystores.existingSecrets` | `/etc/tsl/keys/<file>` | a Secret |

```yaml
# values.yaml
config:
  content: |
    tsl:
      base-url: ${TSL_BASE_URL}
      trust-list-factory:
        template-factory: ee.test_gov.tsl.server.template.PlaceholderValueProcessingTemplateFactory
        signer: ee.test_gov.tsl.server.signature.DefaultTrustedListSigner
        media-type-resolver: ee.test_gov.tsl.server.processor.ApplicationXmlMediaTypeResolver
      trust-lists:
        - serve-as: lotl.xml
          signer:
            keystore: file:/etc/tsl/keys/signer.keystore.p12
            keystore-password: changeit
            signature-parameters-builder: ee.test_gov.tsl.server.signature.TrustedListV6SignatureParametersBuilderFactory
          template:
            source: file:/etc/tsl/templates/lotl.xml.template
            placeholder-mappings:
              '[{OTHER_TSL_LOCATION}]': ${tsl.base-url}/EE_T.xml
```

```sh
helm install tsl oci://ghcr.io/test-government/charts/tsl-test-server --version <version> \
  -f values.yaml \
  --set-file 'templates.files.lotl\.xml\.template=lotl.xml.template' \
  --set 'keystores.files.signer\.keystore\.p12='"$(base64 -w0 signer.keystore.p12)"
```

- **`config.content` is the text of the file**, not a structure of the chart: every key of the
  server and of Spring Boot is yours to write, YAML anchors included, and nothing in it is
  rewritten. A dot in a file name is escaped on the command line (`lotl\.xml\.template`); in a
  values file the name is a plain key.
- **`templates.files` is text.** A file whose bytes must arrive unchanged (CRLF line ends, a
  list that is served without a signer and carries a signature of its own) goes into
  `templates.binaryFiles` as base64.
- **One file, one ConfigMap**, because an object holds 1 MiB: a template of half a megabyte
  is fine, a file above the limit is refused by the cluster. Tools that apply objects on the
  client side and keep a copy in an annotation stop at 256 KiB per object: Argo CD needs
  `ServerSideApply=true` for such a release.
- **The server reads everything once, when it starts.** A change of these values replaces the
  pod (a checksum of them is an annotation of the pod). A change inside an existing ConfigMap
  or Secret is not seen: `kubectl rollout restart deployment/<name>`.

The variables the chart sets:

| Variable | Value | |
|---|---|---|
| `SPRING_CONFIG_ADDITIONAL_LOCATION` | `file:/etc/tsl/config/application.yml`, or `file:examples/<config.example>` | where the configuration is |
| `TSL_BASE_URL` | `baseUrl`, by default the Service's address | for the configuration to read |
| `SERVER_PORT` | `8080` | above a `server.port` of the configuration: the port is the one the chart's objects name |

Any other goes into `extraEnv`, as Kubernetes `env` entries. An entry that names one of the
three is refused: it would stand twice in the pod.

## Metrics

The image serves its metrics at `/actuator/prometheus` on the Service's port, in the Prometheus
text format and without authentication, whatever the values say. The chart tells a Prometheus
where to look, in one of two ways, both off by default:

```yaml
metrics:
  serviceMonitor:
    enabled: true          # a cluster with the Prometheus Operator (monitoring.coreos.com/v1)
    labels:
      release: prometheus  # whatever that Prometheus selects its ServiceMonitors by
  podAnnotations:
    enabled: true          # a Prometheus that reads prometheus.io/scrape, /port and /path
```

Switch on one of them: with both, a Prometheus that reads both scrapes every pod twice.

| Metric | Labels | |
|---|---|---|
| `http_server_requests_seconds` (histogram) | `method`, `uri`, `status`; Spring's `outcome`, `exception`, `error` | requests and their duration. Every list is under `uri="/{tslEntity}"`, an unknown one with `status="404"`; buckets from 5 ms to 60 s |
| `process_cpu_seconds_total`, `process_resident_memory_bytes` | | the process |
| `jvm_memory_used_bytes`, `jvm_gc_pause_seconds`, `jvm_threads_live_threads`, the rest of Micrometer's `jvm_*` | | the JVM; `jvm_gc_pause_seconds` appears with the first collection |

The names and labels in the first two rows are the ones the other Test-Government mocks use
for the same thing.

A configuration (`config.content`) may carry its own
`management.endpoints.web.exposure.include`: the server adds `health` and `prometheus` to that
list and takes nothing from it, so the probes and the metrics do not depend on it. To serve no
metrics, set `management.endpoint.prometheus.access: none` in the configuration.

## Addresses in the lists

A list of lists points at other lists by address, and a template usually takes that address
from the configuration (`'[{OTHER_TSL_LOCATION}]': ${tsl.base-url}/EE_T.xml`). The chart gives
the server `TSL_BASE_URL`: by default `http://<Service>.<namespace>.svc:<port>`, which resolves
anywhere in the cluster. Whoever loads the lists has to reach it: set `baseUrl` when they are
outside the cluster. The server does nothing with the variable by itself; a configuration that
does not read it is not affected.

## More than one pod

The server keeps no state, and `replicaCount` is free. Every pod signs the lists itself when
it starts, with the current time unless the configuration fixes one
(`signer.claimed-signing-time`): two pods serve lists that differ in their signatures, and a
client that compares what it loaded with what it loads next sees a change. One pod is the
default for that reason.

## Security

- The pods meet the Pod Security "restricted" profile, and no value weakens it: not root (the
  image's own user 65532; `security.runAsUser: null` leaves the id to the cluster), no
  privilege escalation, all capabilities dropped, the runtime's default seccomp profile, a
  read-only root file system with `/tmp` as a volume.
- The ServiceAccount has no role, its token is not mounted, and the namespace's Services are
  not injected as environment variables.
- The configuration and the keystores are Secrets of the release. Their content is in the
  release's own record as well (Helm keeps the values): for keys that matter to anything, use
  `config.existingSecret` and `keystores.existingSecrets`. The keys of a trust list for tests
  should matter to nothing.
- The chart has no Ingress and no NetworkPolicy. The server has no authentication and serves
  plain HTTP; Spring Boot's `health`, `info` and `prometheus` addresses are served on the same
  port.
- Whatever trusts a list served here trusts whoever can change this release. Nothing that
  trusts it may be reachable by anything that matters.

## Behind a registry mirror

Only the image's repository changes, and the `helm test` pod follows it:

```yaml
image:
  repository: <mirror>/test-government/tsl-test-server
  tag: sha-<short>
  digest: sha256:<digest>
  pullSecrets:
    - name: <secret>
```

## Versions

- The version in the repository ends in `-SNAPSHOT` between releases and is never published
  under that name.
- A build of `main` is published as chart `x.y.z-dev.<UTC time of the commit>.g<commit>`,
  below `x.y.z` by SemVer, with image `sha-<commit>` and its digest as the defaults. `helm`
  shows such versions with `--devel` or an exact `--version`.
- A git tag `vx.y.z` publishes chart `x.y.z` with image `x.y.z` and its digest. The
  repository has no such tag.
- The values are a contract. A key that is renamed or removed is named in the notes of the
  release that does it.

## Not in this chart

No Ingress, no NetworkPolicy, no autoscaling, no PodDisruptionBudget, no dashboard and no alert
rule: a test tool.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity of the server's pod. |
| baseUrl | string | `http://<Service>.<namespace>.svc:<service.port>` | The address the lists are reached at, given to the server as `TSL_BASE_URL`. The server does nothing with it by itself: a configuration reads it (`${TSL_BASE_URL}`) where a list of lists has to name another list. Whoever loads the lists must be able to reach it. |
| config.content | string | `""` | The server's configuration, the text of an `application.yml` as it is written for the jar (`tsl.trust-list-factory`, `tsl.trust-lists`, any Spring Boot property). Kept in a Secret, because it carries keystore passwords, and named to the server with `SPRING_CONFIG_ADDITIONAL_LOCATION`. Paths in it are paths in the pod: templates are under `/etc/tsl/templates`, keystores under `/etc/tsl/keys`. |
| config.example | string | `"v5-vs-v6.yml"` | The example configuration of the image (a file under `examples/` of the repository) the server runs when neither `content` nor `existingSecret` is set. It needs no file from the values: its templates and keystores are in the image. |
| config.existingSecret | string | `""` | Name of an existing Secret with the key `application.yml`, instead of `content`. |
| extraEnv | list | `[]` | Further environment variables of the server's container, as Kubernetes `env` entries (`name` with `value` or `valueFrom`): `JAVA_TOOL_OPTIONS`, a Spring Boot property, a variable the configuration reads. A name the chart sets itself is refused. |
| extraVolumeMounts | list | `[]` | Extra volume mounts of the server's container. |
| extraVolumes | list | `[]` | Extra volumes of the server's pod. |
| fullnameOverride | string | `""` | Replaces the whole object name (default: the release name, with the chart name appended unless it already contains it). Set it when other configuration has to name the Service: the name is part of the addresses a list of lists points at. |
| image.digest | string | `""` | Image digest (`sha256:` and 64 hexadecimal digits). When set, the reference is `repository:tag@digest` and the digest decides what runs. |
| image.pullPolicy | string | `"IfNotPresent"` | When the kubelet pulls the image. |
| image.pullSecrets | list | `[]` | Names of the pull secrets, as `- name: <secret>`. Used by the server's pod and the `helm test` pod. |
| image.repository | string | `"ghcr.io/test-government/tsl-test-server"` | The server's image. Behind a registry mirror only this changes. |
| image.tag | string | `""` | Image tag: `sha-<short commit>` or a release version. Required unless `digest` is set; `latest` is refused. The image must run as a user other than root (uid 65532). |
| keystores.existingSecrets | list | `[]` | Names of existing Secrets whose keys are mounted in `/etc/tsl/keys` as well. |
| keystores.files | object | `{}` | Keystores and truststores as base64, file name to content: one Secret, mounted in `/etc/tsl/keys`. |
| metrics.podAnnotations.enabled | bool | `false` | Annotate the pod with `prometheus.io/scrape`, `prometheus.io/port` and `prometheus.io/path`: for a Prometheus that finds its targets by these annotations, where there is no ServiceMonitor type. |
| metrics.serviceMonitor.enabled | bool | `false` | Create a ServiceMonitor (`monitoring.coreos.com/v1`) for the Service: for a cluster that runs the Prometheus Operator. The cluster refuses the object without that type. |
| metrics.serviceMonitor.interval | string | `""` | How often Prometheus scrapes; empty leaves it to Prometheus. |
| metrics.serviceMonitor.labels | object | `{}` | Extra labels of the ServiceMonitor: what the Prometheus selects its ServiceMonitors by. |
| metrics.serviceMonitor.scrapeTimeout | string | `""` | How long one scrape may take; empty leaves it to Prometheus. |
| nameOverride | string | `""` | Replaces the chart name in object names and labels. |
| nodeSelector | object | `{}` | Node selector of the server's pod and the `helm test` pod. |
| podAnnotations | object | `{}` | Annotations of the server's pod. |
| podLabels | object | `{}` | Extra labels of the server's pod and the `helm test` pod. |
| priorityClassName | string | `""` | Priority class of the server's pod. |
| probes.liveness.enabled | bool | `true` | Restart the container when the server stops answering. |
| probes.liveness.failureThreshold | int | `3` | Failed attempts before the container is restarted. |
| probes.liveness.periodSeconds | int | `20` | Seconds between attempts. |
| probes.liveness.timeoutSeconds | int | `2` | Seconds one attempt may take. |
| probes.readiness.enabled | bool | `true` | Take the pod out of the Service while the server does not answer. |
| probes.readiness.failureThreshold | int | `3` | Failed attempts before the pod is not ready. |
| probes.readiness.periodSeconds | int | `5` | Seconds between attempts. |
| probes.readiness.timeoutSeconds | int | `2` | Seconds one attempt may take. |
| probes.startup.enabled | bool | `true` | Hold the other probes back until the server answers once. |
| probes.startup.failureThreshold | int | `90` | Attempts before the container is restarted. With `periodSeconds` this is the start-up budget, 180 seconds by default: the server signs every list before it answers. |
| probes.startup.periodSeconds | int | `2` | Seconds between attempts. |
| probes.startup.timeoutSeconds | int | `2` | Seconds one attempt may take. |
| replicaCount | int | `1` | Number of pods. The server keeps nothing: every pod builds the same lists from the same files, but signs them itself, so two pods serve lists with different signatures. |
| resources | object | `{}` | Requests and limits of the server's container. Empty by default: the server has not been load-tested by this repository, so the chart has no figure to offer. The JVM's heap is 75% of the memory limit (`JAVA_TOOL_OPTIONS` of the image). |
| security.fsGroup | int | `65532` | Group that owns the volumes, so that the process can read the mounted Secrets. `null` leaves volumes as the cluster made them. |
| security.runAsGroup | int | `65532` | Group id of the process, as `runAsUser`. |
| security.runAsUser | int | `65532` | User id of the process. The default is the image's own user (`USER` in the Dockerfile). `null` leaves the choice to the image or to the cluster. |
| service.annotations | object | `{}` | Annotations of the Service. |
| service.nodePort | string | `nil` | Fixed node port, used only when `type` is `NodePort`; empty lets the cluster choose. |
| service.port | int | `8080` | Service port. The container listens on 8080. |
| service.type | string | `"ClusterIP"` | Service type. |
| serviceAccount.annotations | object | `{}` | Annotations of the created ServiceAccount. |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the pod. It has no role and its token is not mounted. |
| serviceAccount.name | string | `""` | Name of the ServiceAccount. Empty: the chart's full name when `create` is true, else `default`. |
| templates.binaryFiles | object | `{}` | Templates, or finished lists that have to be served byte for byte, as base64, file name to content: for a file whose line ends or encoding must not change on the way. |
| templates.existingConfigMaps | list | `[]` | Names of existing ConfigMaps whose keys are mounted in `/etc/tsl/templates` as well. |
| templates.files | object | `{}` | Trust list templates as text, file name to content (`--set-file`): each becomes a ConfigMap of its own, because one object holds 1 MiB, and all are mounted in `/etc/tsl/templates`. |
| terminationGracePeriodSeconds | int | `30` | Seconds between the stop signal and the kill. |
| tests.enabled | bool | `true` | Render the `helm test` pod: it calls the server's readiness address through the Service. It exists only while `helm test` runs. |
| tolerations | list | `[]` | Tolerations of the server's pod and the `helm test` pod. |
| volumes.tmp.sizeLimit | string | `"64Mi"` | Size limit of the `emptyDir` at `/tmp`, the only place the server writes (its embedded Tomcat's working directory). Nothing is kept there. |

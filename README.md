# TSL-test-server

Spring Boot application for creating, signing and serving trust lists for testing purposes.

## Prerequisites

For building and running this application, Java 21 is needed.

## Running the application on command line

The application package itself contains only [minimal configuration](src/main/resources/application.yml).
To be able to run the application, additional configuration must be provided via `spring.config.additional-location`.
For more information about available configuration options, see [here](#configuring-the-application).

This example builds the application JAR and runs it using the specified additional configuration.

1. Build the application JAR
   ```shell
   ./mvnw clean package
   ```
2. Start the application
   ```shell
   java -jar target/tsl-test-server-0.1.0-SNAPSHOT.jar --spring.config.additional-location=file:/path/to/my/configuration.yml
   ```

By default, the application is accessible on port `8080`, i.e. http://localhost:8080

Usable example configurations, templates and keystores can be found in the [`examples/`](examples) directory.
For more information see [here](examples/README.md).

## Running the container

The [`Dockerfile`](Dockerfile) builds the application JAR and an image that runs it.
The image is published as `ghcr.io/test-government/tsl-test-server`:
* `sha-<commit>` for every commit on `main`;
* `<version>` for a release tag `v<version>`.

There is no `latest` tag: pin one of the above.

The image contains the [`examples/`](examples) directory at `/app/examples`, and `/app` is the working directory,
so the example configurations run as they are written:

```shell
docker run --rm -p 8080:8080 \
  -e SPRING_CONFIG_ADDITIONAL_LOCATION=file:examples/v5-vs-v6.yml \
  ghcr.io/test-government/tsl-test-server:<tag>
```

To run your own configuration, mount it together with its templates and keystores, and point
`SPRING_CONFIG_ADDITIONAL_LOCATION` at it. Paths in the configuration are the paths inside the container:

```shell
docker run --rm -p 8080:8080 \
  -v /path/to/my/config:/config:ro \
  -e SPRING_CONFIG_ADDITIONAL_LOCATION=file:/config/configuration.yml \
  ghcr.io/test-government/tsl-test-server:<tag>
```

Without a configuration the application stops at startup, as the JAR does.

About the image:
* It runs as the numeric user `65532:65532`, needs no capability, and writes only to `/tmp`.
  With a read-only root file system, make `/tmp` writable (`--read-only --tmpfs /tmp`).
* The mounted files must be readable by that user.
* Health is served by Spring Boot Actuator: `/actuator/health`, `/actuator/health/liveness` and
  `/actuator/health/readiness`.
* Metrics are served at `/actuator/prometheus`, in the Prometheus text format and without
  authentication: `http_server_requests_seconds` (a histogram with the labels `method`, `uri` and
  `status`, buckets from 5 ms to 60 s; every list is under `uri="/{tslEntity}"`),
  `process_cpu_seconds_total`, `process_resident_memory_bytes` and Micrometer's `jvm_*`. The same
  names as in the other Test-Government mocks.
* A configuration that sets `management.endpoints.web.exposure.include` keeps `health` and
  `prometheus` all the same: the server adds the two to the list and removes nothing. Metrics
  are switched off with `management.endpoint.prometheus.access: none`.
* The heap is 75% of the container's memory limit (`JAVA_TOOL_OPTIONS`); set the variable to size it differently.

## Running on Kubernetes

The Helm chart in [`helm/tsl-test-server`](helm/tsl-test-server) is published with every image, as
`oci://ghcr.io/test-government/charts/tsl-test-server`. Its values carry the application's configuration, the
templates and the keystores: see the [chart's README](helm/tsl-test-server/README.md).

## Development

Checks that need no Docker run through [Devbox](https://www.jetify.com/devbox): `devbox run ci`
([`scripts/ci.sh`](scripts/ci.sh)), the chart's ([`scripts/chart.sh`](scripts/chart.sh)) among them.
The image is checked by building it and running [`scripts/smoke.sh`](scripts/smoke.sh) against it:

```shell
docker build -t tsl-test-server .
sh scripts/smoke.sh tsl-test-server
```

## Configuring the application

The following chapters describe application-specific configuration parameters.
For common Spring Boot properties see [here](https://docs.spring.io/spring-boot/appendix/application-properties/index.html).

### Trust List factory

The following configuration parameters specify the base implementation classes for generating and signing trust lists.

| Configuration parameter | Required | Description | Example |
| ----------------------- | -------- | ----------- | ------- |
| `tsl.trust-list-factory.template-factory` | YES | Implementing<sup>1</sup> class for loading and processing trust list templates. | `ee.test_gov.tsl.server.template.SimpleTemplateFactory` |
| `tsl.trust-list-factory.signer` | YES | Implementing<sup>2</sup> class for signing trust list templates. | `ee.test_gov.tsl.server.signature.DefaultTrustedListSigner` |
| `tsl.trust-list-factory.media-type-resolver` | YES | Implementing<sup>3</SUP> class for resolving trust list mime types. | `ee.test_gov.tsl.server.processor.ApplicationXmlMediaTypeResolver` |

<sup>1</sup> An implementation of a template factory must implement `Function<TemplateConfigurationProvider, DSSDocument>`.
For available options see [here](#functiontemplateconfigurationproviderdssdocument).

<sup>2</sup> An implementation of a trust list signer must implement `BiFunction<DSSDocument, SignerConfigurationProvider, DSSDocument>`.
For available options see [here](#bifunctiondssdocumentsignerconfigurationproviderdssdocument).

<sup>3</sup> An implementation of a media type resolver must implement `Function<TrustListConfigurationProvider, MediaType>`.
For available options see [here](#functiontrustlistconfigurationprovidermediatype).

### Individual Trust Lists

The `tsl.trust-lists` is an array of configuration parameter blocks for configuring an arbitrary amount of individual trust lists.

| Configuration parameter | Required | Description | Example |
| ----------------------- | -------- | ----------- | ------- |
| `tsl.trust-lists[i].serve-as` | YES | A string specifying the path<sup>1</sup> for serving this trust list. | `my-trust-list.xml` |
| `tsl.trust-lists[i].template` | YES | A block of parameters specifying how the template for this trust list is loaded and processed. | - |
| `tsl.trust-lists[i].signer` | NO | A block of parameters specifying how the template for this trust list is signed. If not specified, then the template won't be signed. | - |

<sup>1</sup> For example, if the path of the trust list is `my-trust-list.xml` and the server runs on port `8080`,
then the trust list will be available on `http://localhost:8080/my-trust-list.xml`.

The `tsl.trust-lists[i].template` blocks specify the following configuration parameters:

| Configuration parameter | Required | Description | Example |
| ----------------------- | -------- | ----------- | ------- |
| `tsl.trust-lists[i].template.source` | YES | The source of the template. | `file:/path/to/my-trust-list.xml.template` |
| `tsl.trust-lists[i].template.charset` | NO | The charset of the template source for when the template needs to be processed as text. Defaults to `UTF-8` if not specified. | `UTF-8` |
| `tsl.trust-lists[i].template.placeholder-mappings` | NO | A block of key-value<sup>2</sup> pairs for mapping template placeholder strings to concrete value strings. | - |
| `tsl.trust-lists[i].template.placeholder-processors` | NO | A block of key-value<sup>2</sup> pairs for specifying implementing<sup>3</sup> classes for processing specific placeholders. | - |

<sup>2</sup> In case a placeholder key contains special characters, it must be quoted and wrapped inside square brackets.
For example, a placeholder key `{PLACEHOLDER}` must be formatted as `'[{PLACEHOLDER}]'`.
An example YAML configuration:

```yaml
placeholder-mappings:
  '[{PLACEHOLDER}]': 'value'
placeholder-processors:
  '[{PLACEHOLDER}]': ee.test_gov.tsl.server.processor.KeyStoreResourceToBase64CertificateMapper
```

<sup>3</sup> An implementation of a placeholder processor must implement `UnaryOperator<String>`.
For available options see [here](#unaryoperatorstring).

The `tsl.trust-lists[i].signer` blocks, if present, specify the following configuration parameters:

| Configuration parameter | Required | Description | Example |
| ----------------------- | -------- | ----------- | ------- |
| `tsl.trust-lists[i].signer.keystore` | YES | The keystore containing the key-pair for singing a trust list. | `file:/path/to/my-keystore.p12` |
| `tsl.trust-lists[i].signer.keystore-password` | YES | Password for the signer keystore. | `changeit` |
| `tsl.trust-lists[i].signer.keystore-type` | NO | Signer keystore type. Defaults to `PKCS12` if not specified. | `PKCS12` |
| `tsl.trust-lists[i].signer.key-alias` | NO | Alias for the signer key from the specified keystore. Picks the first available key if not specified. | `mykey` |
| `tsl.trust-lists[i].signer.signature-parameters-builder` | YES | Implementing<sup>4</sup> class for creating signature parameter builders. | `ee.test_gov.tsl.server.signature.TrustedListV6SignatureParametersBuilderFactory` |
| `tsl.trust-lists[i].signer.signature-digest-algorithm` | NO | Signature digest algorithm. If not specified, the implementation-specific digest algorithm will be used. | `SHA256` |
| `tsl.trust-lists[i].signer.reference-digest-algorithm` | NO | Reference digest algorithm. If not specified, the implementation-specific digest algorithm will be used. | `SHA256` |
| `tsl.trust-lists[i].signer.claimed-signing-time` | NO | Claimed signing time as ISO instant. If not specified, the current time will be used. | `2024-08-22T10:32:56Z` |

<sup>4</sup> An implementation of a signature parameter builder factory must implement `BiFunction<CertificateToken, DSSDocument, AbstractTrustedListSignatureParametersBuilder>`.
For available options see [here](#bifunctioncertificatetokendssdocumentabstracttrustedlistsignatureparametersbuilder).

## Available implementations

The following chapters list available implementing classes for specific interfaces.

### BiFunction<CertificateToken,DSSDocument,AbstractTrustedListSignatureParametersBuilder>

* `ee.test_gov.tsl.server.signature.TrustedListV5SignatureParametersBuilderFactory` - creates a signature parameters
  builder of type `eu.europa.esig.dss.xades.tsl.TrustedListV5SignatureParametersBuilder` for creating TLv5 signatures.
* `ee.test_gov.tsl.server.signature.TrustedListV6SignatureParametersBuilderFactory` - creates a signature parameters
  builder of type `eu.europa.esig.dss.xades.tsl.TrustedListV6SignatureParametersBuilder` for creating TLv6 signatures.

### BiFunction<DSSDocument,SignerConfigurationProvider,DSSDocument>

* `ee.test_gov.tsl.server.signature.DefaultTrustedListSigner` - signs a trust list template according to the
  configuration. Uses all the configuration parameters of the `tsl.trust-lists[i].signer` block.

### Function<TemplateConfigurationProvider,DSSDocument>

* `ee.test_gov.tsl.server.template.PlaceholderValueProcessingTemplateFactory` - loads a template as a string and
  replaces its placeholders with concrete values according to the configured mappings.
  In case a placeholder processor is configured for a placeholder, its mapped value will be run through that processor
  before injecting it into the template.
  Uses the following configuration parameters:
  - `tsl.trust-lists[i].template.source` for locating the resource to load the template from.
  - `tsl.trust-lists[i].template.charset` for parsing the template as a string and re-serializing the processed template
    string.
  - `tsl.trust-lists[i].template.placeholder-mappings` for mapping the specified placeholders to specific values.
  - `tsl.trust-lists[i].template.placeholder-processors` for processing the specified placeholder values before
    injecting them into the template.
* `ee.test_gov.tsl.server.template.SimpleTemplateFactory` - loads a template as a binary without performing any
  additional processing.
  Uses the following configuration parameters:
  - `tsl.trust-lists[i].template.source` for locating the resource to load the template from.

### Function<TrustListConfigurationProvider,MediaType>

* `ee.test_gov.tsl.server.processor.ApplicationXmlMediaTypeResolver` - always returns `application/xml`.

### UnaryOperator\<String>

* `ee.test_gov.tsl.server.processor.KeyStoreResourceToBase64CertificateMapper` - loads a single certificate from a
  keystore/truststore specified in the input string, and returns it as a base64-encoded string.
  The input string is expected to be in one of two supported formats:
  - A resource, e.g. `file:/path/to/my-truststore.p12`.
    The first available certificate from the specified keystore/truststore is returned.
    **NB:** While Java should be able to open keystores without providing a password, accessing certificate entries
    might fail if not supported by the keystore implementation!
  - A pipe-separated (`|`) list of values, e.g. `file:/path/to/my-truststore.p12|pass:changeit|alias:mycert`.
    Exactly one such value must define a resource as specified above.
    Other optional values are as follows:
    - Alias of the certificate to extract. Must be prefixed with `alias:`, e.g. `alias:mycert`.
    - Password of the keystore/truststore. Must be prefixed with `pass:`, e.g. `pass:changeit`.
    - Type of the keystore/truststore. Must be prefixed with `type:`, e.g. `type:PKCS12`.
      Defaults to `PKCS12` if type is not specified.
* `ee.test_gov.tsl.server.processor.KeyStoreResourceToMultipleBase64CertificatesMapper` - loads an arbitrary number of
  certificates from a keystore/truststore specified in the input string, and returns a list of base64-encoded
  certificates concatenated into a string.
  The input string is expected to be a pipe-separated (`|`) list of values,
  e.g. `file:/path/to/my-truststore.p12|pass:changeit|alias:mycert`.
  Exactly one such value must define a resource, e.g. `file:/path/to/my-truststore.p12`.
  Other optional values are as follows:
  - A comma-separated list of aliases of the certificates to extract. Must be prefixed with `alias:`,
    e.g. `alias:mycert-1,mycert-2`.
    Defaults to all certificates in the keystore/truststore if not specified.
  - Password of the keystore/truststore. Must be prefixed with `pass:`, e.g. `pass:changeit`.
  - Type of the keystore/truststore. Must be prefixed with `type:`, e.g. `type:PKCS12`.
    Defaults to `PKCS12` if type is not specified.
  - Delimiter between individual certificates in the concatenated output string. Must be prefixed with `delimiter:`,
    e.g. `delimiter:</cert><cert>`.
    Defaults to an empty string if not specified.
  - Prefix of the concatenated output string. Must be prefixed with `prefix:`, e.g. `prefix:<certificates><cert>`.
    Defaults to an empty string if not specified.
  - Suffix of the concatenated output string. Must be prefixed with `suffix:`, e.g. `suffix:</cert></certificates>`.
    Defaults to an empty string if not specified.

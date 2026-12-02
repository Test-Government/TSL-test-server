{{/*
Expand the name of the chart.
*/}}
{{- define "tsl-test-server.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Fully qualified name: the release name when it contains the chart name, else <release>-<chart>.
*/}}
{{- define "tsl-test-server.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Selector labels.
*/}}
{{- define "tsl-test-server.selectorLabels" -}}
app.kubernetes.io/name: {{ include "tsl-test-server.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Common labels. The chart's version is the only one there is: the image is named by the values.
*/}}
{{- define "tsl-test-server.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "tsl-test-server.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Labels of the helm test pod. Its name label is its own and it has none of the selector labels
as a pair: the Service never selects it.
*/}}
{{- define "tsl-test-server.testLabels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/name: {{ printf "%s-test" (include "tsl-test-server.name" . | trunc 58 | trimSuffix "-") }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: test
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Name of the ServiceAccount the pods run as.
*/}}
{{- define "tsl-test-server.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "tsl-test-server.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
The image reference: repository[:tag][@digest]. One of the two is required: no tag is guessed.
*/}}
{{- define "tsl-test-server.image" -}}
{{- if not (or .Values.image.tag .Values.image.digest) -}}
{{- fail "image.tag or image.digest is required: a chart from a checkout has no default, because no tag follows the checkout. Take a sha-<short commit> or release tag of ghcr.io/test-government/tsl-test-server and, better, its digest: --set image.tag=sha-<short> --set image.digest=sha256:<digest>." -}}
{{- end -}}
{{- .Values.image.repository }}{{ with .Values.image.tag }}:{{ . }}{{ end }}{{ with .Values.image.digest }}@{{ . }}{{ end }}
{{- end }}

{{/*
The address of the Service inside the cluster.
*/}}
{{- define "tsl-test-server.serviceUrl" -}}
{{- printf "http://%s.%s.svc:%v" (include "tsl-test-server.fullname" .) .Release.Namespace (.Values.service.port | int64) -}}
{{- end }}

{{/*
TSL_BASE_URL: what baseUrl gives, else the Service's own address.
*/}}
{{- define "tsl-test-server.baseUrl" -}}
{{- .Values.baseUrl | default (include "tsl-test-server.serviceUrl" .) | trimSuffix "/" -}}
{{- end }}

{{/*
Name of the Secret that holds application.yml: the chart's own, or the existing one. Empty when
the server runs an example of the image. Both at once are refused.
*/}}
{{- define "tsl-test-server.configSecretName" -}}
{{- if and .Values.config.content .Values.config.existingSecret -}}
{{- fail "config.content and config.existingSecret are both set: the server reads one application.yml. Remove one of them." -}}
{{- end -}}
{{- if .Values.config.content -}}
{{- printf "%s-config" (include "tsl-test-server.fullname" .) -}}
{{- else -}}
{{- .Values.config.existingSecret -}}
{{- end -}}
{{- end }}

{{/*
SPRING_CONFIG_ADDITIONAL_LOCATION: the mounted application.yml, else the image's example.
*/}}
{{- define "tsl-test-server.configLocation" -}}
{{- if include "tsl-test-server.configSecretName" . -}}
file:/etc/tsl/config/application.yml
{{- else -}}
{{- printf "file:examples/%s" .Values.config.example -}}
{{- end -}}
{{- end }}

{{/*
Name of the ConfigMap of one template file. File names are not object names (capitals,
underscores), so the object is named by a hash of the file's name.
Usage: include "tsl-test-server.templateConfigMapName" (dict "root" $ "file" $name)
*/}}
{{- define "tsl-test-server.templateConfigMapName" -}}
{{- printf "%s-template-%s" (include "tsl-test-server.fullname" .root) (sha256sum .file | trunc 10) -}}
{{- end }}

{{/*
The ConfigMaps mounted in /etc/tsl/templates, one name per line: the chart's own, then the
existing ones. A file name in both maps is refused: one file cannot have two contents.
*/}}
{{- define "tsl-test-server.templateConfigMaps" -}}
{{- range $name, $_ := .Values.templates.binaryFiles }}
{{- if hasKey $.Values.templates.files $name }}
{{- fail (printf "templates.files and templates.binaryFiles both have %s: a file has one content. Remove it from one of them." $name) }}
{{- end }}
{{- end }}
{{- range $name, $_ := merge (dict) .Values.templates.files .Values.templates.binaryFiles }}
{{ include "tsl-test-server.templateConfigMapName" (dict "root" $ "file" $name) }}
{{- end }}
{{- range .Values.templates.existingConfigMaps }}
{{ . }}
{{- end }}
{{- end }}

{{/*
The Secrets mounted in /etc/tsl/keys, one name per line: the chart's own, then the existing ones.
*/}}
{{- define "tsl-test-server.keystoreSecrets" -}}
{{- if .Values.keystores.files }}
{{ printf "%s-keystores" (include "tsl-test-server.fullname" .) }}
{{- end }}
{{- range .Values.keystores.existingSecrets }}
{{ . }}
{{- end }}
{{- end }}

{{/*
The container's environment: what the chart owns first, then extraEnv, which may not name a
variable set before it.
*/}}
{{- define "tsl-test-server.env" -}}
{{- $owned := dict "SPRING_CONFIG_ADDITIONAL_LOCATION" "config" "TSL_BASE_URL" "baseUrl" "SERVER_PORT" "the chart (the container port is 8080; the Service's port is service.port)" -}}
- name: SPRING_CONFIG_ADDITIONAL_LOCATION
  value: {{ include "tsl-test-server.configLocation" . | quote }}
- name: TSL_BASE_URL
  value: {{ include "tsl-test-server.baseUrl" . | quote }}
# Above a `server.port` of the configuration: the port is the one the chart's objects name.
- name: SERVER_PORT
  value: "8080"
{{- range .Values.extraEnv }}
{{- if hasKey $owned .name }}
{{- fail (printf "extraEnv must not set %s: that variable is set by %s. Change it there and remove it from extraEnv." .name (get $owned .name)) }}
{{- end }}
{{- end }}
{{- with .Values.extraEnv }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
The pod-level security context of both pods. Everything but the ids is fixed: the Pod Security
"restricted" profile is not a default that values can weaken.
*/}}
{{- define "tsl-test-server.podSecurityContext" -}}
runAsNonRoot: true
{{- with .Values.security.runAsUser }}
runAsUser: {{ . }}
{{- end }}
{{- with .Values.security.runAsGroup }}
runAsGroup: {{ . }}
{{- end }}
{{- with .Values.security.fsGroup }}
fsGroup: {{ . }}
{{- end }}
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{/*
The container-level security context of every container the chart runs.
*/}}
{{- define "tsl-test-server.containerSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
privileged: false
capabilities:
  drop:
    - ALL
{{- end }}

{{/*
A probe on one of Spring Boot's health addresses.
Usage: include "tsl-test-server.probe" (dict "group" "readiness" "probe" .Values.probes.readiness)
*/}}
{{- define "tsl-test-server.probe" -}}
httpGet:
  path: /actuator/health/{{ .group }}
  port: http
periodSeconds: {{ .probe.periodSeconds }}
timeoutSeconds: {{ .probe.timeoutSeconds }}
failureThreshold: {{ .probe.failureThreshold }}
{{- end }}

{{- define "pg.name" -}}globalcorp-postgres{{- end -}}

{{- define "pg.labels" -}}
app.kubernetes.io/name: {{ include "pg.name" . }}
app.kubernetes.io/part-of: globalcorp
app.kubernetes.io/component: database
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{- define "pg.selectorLabels" -}}
app.kubernetes.io/name: {{ include "pg.name" . }}
{{- end -}}

{{/* Environment variable holding a database's password, e.g. retail -> RETAIL_PASSWORD. */}}
{{- define "pg.passwordVar" -}}{{ . | upper | replace "-" "_" }}_PASSWORD{{- end -}}

{{/* Space-separated database names, for the init script. */}}
{{- define "pg.dbNames" -}}
{{- $names := list -}}
{{- range .Values.databases }}{{ $names = append $names .name }}{{ end -}}
{{- join " " $names -}}
{{- end -}}

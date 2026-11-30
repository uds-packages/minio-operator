{{/*
Copyright 2026 Defense Unicorns
SPDX-License-Identifier: AGPL-3.0-or-later OR LicenseRef-Defense-Unicorns-Commercial
*/}}

{{/* Accept a native image reference or the existing repository/tag/digest values interface. */}}
{{- define "uds.tenant.image" -}}
{{- if kindIs "string" . -}}
{{- . -}}
{{- else if .repository -}}
{{- printf "%s:%s" .repository (required "image.tag or image.digest is required" (.digest | default .tag)) -}}
{{- end -}}
{{- end -}}

{{/* Normalize chart convenience values, then pass all remaining native Tenant fields through. */}}
{{- define "uds.tenant.spec" -}}
{{- $tenant := deepCopy .Values.tenant -}}
{{- $spec := omit $tenant "name" "image" "configSecret" "certificate" "metrics" "pools" "scheduler" "s3" -}}
{{- with include "uds.tenant.image" ($tenant.image | default (dict)) -}}
  {{- $_ := set $spec "image" . -}}
{{- end -}}
{{- if and (kindIs "map" $tenant.image) (not (hasKey $tenant "imagePullPolicy")) -}}
  {{- $_ := set $spec "imagePullPolicy" ($tenant.image.pullPolicy | default "IfNotPresent") -}}
{{- end -}}
{{- $secret := $tenant.configSecret | default (dict) -}}
{{- $configuration := $tenant.configuration | default (dict) -}}
{{- if and $secret.name $configuration.name (ne $secret.name $configuration.name) -}}
  {{- fail "tenant.configuration.name and tenant.configSecret.name must match" -}}
{{- end -}}
{{- with $secret.name -}}
  {{- $_ := set $spec "configuration" (dict "name" .) -}}
{{- end -}}
{{- range $key, $value := ($tenant.certificate | default (dict)) -}}
  {{- if not (hasKey $tenant $key) -}}
    {{- $_ := set $spec $key $value -}}
  {{- end -}}
{{- end -}}
{{- if dig "s3" "bucketDNS" false $tenant -}}
  {{- fail "tenant.s3.bucketDNS is obsolete; use tenant.features.bucketDNS" -}}
{{- end -}}
{{- $pools := list -}}
{{- range $tenant.pools -}}
  {{- $pool := omit . "size" "storageClassName" "storageAnnotations" "storageLabels" -}}
  {{- if not .volumeClaimTemplate -}}
    {{- $metadata := dict "name" "data" -}}
    {{- with .storageAnnotations }}{{ $_ := set $metadata "annotations" . }}{{ end -}}
    {{- with .storageLabels }}{{ $_ := set $metadata "labels" . }}{{ end -}}
    {{- $claim := dict "accessModes" (list "ReadWriteOnce") "resources" (dict "requests" (dict "storage" (.size | default "10Gi"))) -}}
    {{- with .storageClassName }}{{ $_ := set $claim "storageClassName" . }}{{ end -}}
    {{- $_ := set $pool "volumeClaimTemplate" (dict "metadata" $metadata "spec" $claim) -}}
  {{- end -}}
  {{- $_ := set $pool "name" (.name | default "") -}}
  {{- $_ := set $pool "servers" (.servers | default 4) -}}
  {{- $_ := set $pool "volumesPerServer" (.volumesPerServer | default 4) -}}
  {{- $pools = append $pools $pool -}}
{{- end -}}
{{- $_ := set $spec "pools" $pools -}}
{{- with $spec.kes -}}
  {{- $kes := omit . "configuration" -}}
  {{- with .image }}{{ $_ := set $kes "image" (include "uds.tenant.image" .) }}{{ end -}}
  {{- if .configuration }}{{ $_ := set $kes "kesSecret" (dict "name" "kes-configuration") }}{{ end -}}
  {{- $_ := set $spec "kes" $kes -}}
{{- end -}}
{{/* Omit empty optional values without dropping explicit false booleans or poolsMetadata. */}}
{{- range $key, $value := $spec -}}
  {{- if and (empty $value) (not (kindIs "bool" $value)) (ne $key "poolsMetadata") -}}
    {{- $_ := unset $spec $key -}}
  {{- end -}}
{{- end -}}
{{- toYaml $spec -}}
{{- end -}}

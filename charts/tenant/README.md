# UDS MinIO Tenant Chart

This is a package-owned chart, not a vendored upstream chart. It declares a MinIO
`minio.min.io/v2` Tenant directly, following the same resource-ownership approach as
[UDS KubeVirt](https://github.com/uds-packages/kubevirt). It contains no downloaded chart,
build-time source patch, or operator-version pin. The operator and CRD remain upstream-owned.
See [ADR 0001](../../docs/adr/0001-own-the-tenant-chart.md) for the ownership decision and alternatives.

The chart version tracks this chart's interface, independently of the operator version.
Package/flavor values select application images. Keep this chart's version and the local
chart reference in `zarf.yaml` or `common/zarf.yaml` synchronized when changing its interface.
The existing Zarf chart name and Helm release names remain unchanged so upgrades do not
transfer the Tenant between Helm releases.

## Values

Fields under `tenant` pass through to `Tenant.spec`, including `sideCars.resources` and
other native operator settings. The chart retains these compatibility aliases:

- `tenant.name` names the Tenant, not a spec field.
- `tenant.image` accepts the existing `repository`, `tag`/`digest`, and `pullPolicy` object,
  or a native image-reference string. Images belong in package/flavor values.
- `tenant.configSecret.name` selects `spec.configuration.name`. An explicitly supplied
  `tenant.configuration.name` must match it. With `existingSecret: false`, the chart creates
  a configuration Secret using `accessKey` and `secretKey`; package defaults use a Secret
  managed by the UDS configuration chart instead.
- `tenant.certificate` fields are flattened into spec. Native spec fields take precedence.
- Pool `size`, `storageClassName`, `storageAnnotations`, and `storageLabels` construct the
  pool's PVC template. A native `volumeClaimTemplate` takes precedence. Other pool fields,
  including `resources`, scheduling, and security contexts, pass through unchanged.
- `tenant.metrics` controls Prometheus annotations on the Tenant.
- `tenant.scheduler` retains the upstream chart's top-level scheduler placement.
- `tenant.kes.image` also accepts an image object; `tenant.kes.configuration` creates the
  `kes-configuration` Secret. Other KES fields pass through to the native API.

The optional `ingress.api`, `ingress.console`, and templated `extraResources` interfaces
remain available. Defaults use UDS exposure instead of Kubernetes Ingress resources.
Only package-owned images are bundled automatically; enabling additional containers or KES
requires including their images in the Zarf package.

No preparation task is needed. Use normal Helm lint/template and Zarf inspection commands.
Validate native settings against the CRD shipped by the operator you deploy.

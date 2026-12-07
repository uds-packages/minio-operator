# Own the MinIO Tenant Chart

The [MinIO operator repository](https://github.com/minio/operator) is archived
(confirmed on 2026-11-30), and its v7.1.1 tenant chart omits `sideCars` even though the operator
supports resource settings for its built-in sidecar and init container. We will render the
Tenant CR with a small package-owned chart, rather than depend on a future upstream fix,
so deployments can declare resources explicitly in quota-enforced namespaces.

## Decision

Own the Tenant resource templates and compatibility adapters, not a vendored copy of the
upstream chart. Follow the resource-ownership approach used by
[UDS KubeVirt](https://github.com/uds-packages/kubevirt): render the custom resource directly
and pass native API fields through, adapting existing chart convenience values where needed.

Keep the existing Tenant Helm release boundary and override paths. Continue sourcing the
operator chart and CRD from the pinned upstream release; container images remain separately
pinned in package/flavor values. The package-owned Tenant chart has its own interface version,
independent of the operator version. Setup Job resources belong in the existing UDS config chart.

## Considered Options

- **LimitRange defaults:** valid as an environment-level workaround, but do not expose the
  missing workload configuration and introduce deployment-order dependencies.
- **Vendor the upstream chart:** preserves its implementation but adds a copied third-party
  chart when only the Tenant resource and compatibility interface are needed.
- **Fetch and patch at build time:** keeps the patch small but adds preparation tasks,
  source/checksum pins, build dependencies, and special handling for source-only inspection.
- **Wait for an upstream fix:** not a dependable path for an archived repository.

## Consequences

We own these templates and their compatibility behavior. There is no moving upstream chart
to mirror, but any future operator fork or CRD change requires an explicit compatibility review.
New native Tenant settings usually need no template change; changes to compatibility aliases,
defaults, or auxiliary resources remain our responsibility.

Compare default and representative override renders against the previous implementation and
validate Tenant resources against the supported CRD. Retaining release names avoids a deliberate
ownership transfer, but structural comparisons alone do not establish live upgrade safety.

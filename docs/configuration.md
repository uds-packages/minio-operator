# Configuration

MinIO uses the upstream [operator chart](https://github.com/minio/operator/tree/master/helm/operator),
a small [package-owned Tenant chart](../charts/tenant/README.md), and a UDS configuration chart.

## Table of Contents

- [Package Signature Verification](#package-signature-verification)
- [Networking](#networking)
- [Storage Pools](#storage-pools)
- [Exposing MinIO storage pool parameters for deploy-time overrides](#exposing-minio-storage-pool-parameters-for-deploy-time-overrides)
- [Container Resources](#container-resources)
- [Resource Provisioning](#resource-provisioning)
- [Cross-Namespace Password](#cross-namespace-password)
- [SSO](#sso)
- [Network Encryption](#network-encryption)
- [Volume Encryption](#volume-encryption)

## Package Signature Verification

See [Verify a Package](../README.md#verify-a-package) in the README for the first signed releases and package source paths. Replace `<version>` and `<flavor>` with your package version and flavor. For signed releases, configure the settings below to avoid signature verification failures during bundle creation.

### CLI Next — `bundle.uds.hcl`

```hcl
package "minio-operator" {
  source = "oci://ghcr.io/uds-packages/minio-operator:<version>-<flavor>"

  signature_verification {
    keyless {
      certificate_identity    = "https://github.com/uds-packages/minio-operator/.github/workflows/release.yaml@refs/heads/main"
      certificate_oidc_issuer = "https://token.actions.githubusercontent.com"
    }
  }
}
```

### Classic — `uds-bundle.yaml`

```yaml
packages:
  - name: minio-operator
    repository: ghcr.io/uds-packages/minio-operator
    ref: <version>-<flavor>
    keylessVerification:
      certificateIdentity: https://github.com/uds-packages/minio-operator/.github/workflows/release.yaml@refs/heads/main
      certificateOIDCIssuer: https://token.actions.githubusercontent.com
```

## Networking

Network policies are controlled via the `uds-minio-config` chart and follow [similar networking patterns as the Reference Package](https://github.com/uds-packages/reference-package/blob/main/docs/networking-patterns.md).

The built-in tenant uses the `minio` namespace. When the operator also manages tenants in other namespaces, configure `operatorAdditionalNetworkAllow` on `uds-minio-config` through a [Next bundle values file](../bundle/values/minio-operator.yaml). Operator-to-tenant management traffic uses port 9000, while tenants use the operator's port 4221 update service during operator-managed upgrades. The upstream operator watches all namespaces by default; if `WATCHED_NAMESPACE` is explicitly set in the operator environment, it must include every target namespace.

```yaml
uds-minio-config:
  operatorAdditionalNetworkAllow:
    - direction: Egress
      selector:
        app.kubernetes.io/name: operator
      remoteNamespace: "*"
      port: 9000
      description: MinIO operator communication with tenants
    - direction: Ingress
      selector:
        app.kubernetes.io/name: operator
      remoteNamespace: "*"
      port: 4221
      description: MinIO tenant access to the operator update service
```

Reference this file from the bundle's `package "minio-operator"` block with `values_files = ["values/minio-operator.yaml"]`. The wildcard can be replaced with individual tenant namespaces for a narrower policy. `operatorAdditionalNetworkAllow` is rendered only into the operator `Package`; the existing `additionalNetworkAllow` value remains scoped to the built-in tenant `Package`. Each external tenant's UDS `Package` must provide the reciprocal ingress on port 9000 and egress on port 4221.

## Storage Pools

The Minio Operator package by default deploys a minimal resource footprint to work in CI jobs and on lower resourced systems. To change the storage pool in a Next bundle, add the following to its package values file:

```yaml
minio-tenant:
  tenant:
    pools:
      - servers: 4
        name: pool-0
        volumesPerServer: 4
        size: 10Gi
```

## Exposing MinIO storage pool parameters for deploy-time overrides

When importing this package into a Next bundle, storage pool parameters can also be exposed as bundle variables. Put the following in the package values file:

```yaml
minio-tenant:
  tenant:
    pools:
      - name: {{ .vars.minio_operator.pool_name }}
        volumesPerServer: {{ .vars.minio_operator.volumes_per_server }}
        servers: {{ .vars.minio_operator.servers }}
        size: {{ .vars.minio_operator.pvc_size }}
```

Set these variables in `config.uds.hcl` (or `defaults.uds.hcl` for values embedded in the bundle):

```hcl
variables = {
  minio_operator = {
    pool_name          = "pool-1"
    volumes_per_server = 2
    servers            = 2
    pvc_size           = "5Gi"
  }
}
```

For more details on storage pool requirements see the [Minio documentation](https://min.io/docs/minio/kubernetes/upstream/reference/operator-crd.html#pool).

## Container Resources

Configure all MinIO containers when namespace quotas require CPU and memory requests.
Pool resources apply only to the main MinIO container. `tenant.sideCars.resources` applies to
both the operator's built-in `sidecar` and its `validate-arguments` init container.
`job.resources` applies to every application setup Job created by `uds-minio-config`.

For a Next bundle, put these settings in the package values file:

```yaml
minio-tenant:
  tenant:
    sideCars:
      resources:
        requests:
          cpu: 100m
          memory: 200Mi
        limits:
          cpu: 500m
          memory: 512Mi
    # Lists replace the defaults; include the complete desired pool configuration.
    pools:
      - name: pool-0
        servers: 1
        volumesPerServer: 4
        size: 1Gi
        resources:
          requests:
            cpu: 250m
            memory: 512Mi
          limits:
            cpu: "1"
            memory: 1Gi
uds-minio-config:
  job:
    resources:
      requests:
        cpu: 100m
        memory: 200Mi
      limits:
        cpu: 500m
        memory: 512Mi
```

For Classic bundle chart overrides, use `tenant.sideCars.resources` on `minio-tenant` and
`job.resources` on `uds-minio-config` in the `minio-operator` component.
These are example sizes, not workload sizing recommendations. Defaults remain empty for
backward compatibility; choose resources that fit the workload and aggregate namespace quota.
Custom init containers, additional sidecars, and injected service-mesh containers need their own
resource configuration. A LimitRange is not necessary for these MinIO containers once their
required requests and limits are explicit, but other workloads may still need defaults.

The [package-owned Tenant chart](../charts/tenant/README.md) renders native Tenant API fields,
including `sideCars`, directly. It is not a vendored upstream chart and needs no source download,
patch, or preparation task. Existing image, pool sizing, certificate, and Secret override paths
remain supported. Its local chart version is independent of the upstream operator version;
application image pins remain in package/flavor values under the existing update workflow.
External tenant packages such as `minio-operator-cr` must configure their own Tenant and setup
Job resources; updating the operator package alone does not change those tenants.

## Resource Provisioning

This package can provision buckets, policies, and scoped credentials for an application. Add an `apps` list under `uds-minio-config` in the package values file. For example:

```yaml
uds-minio-config:
  apps:
    - name: mc-cli # App name
      user: mc-cli # Access Key ID; must be unique and differ from the root credential
      namespace: mc-cli
      remoteSelector:
        job-name: minio-job
      bucketNames:
        - mc-cli-test-bucket
      policy: "" # Optional scoped policy; empty uses the chart's default
      copyPassword:
        enabled: true
        secretName: ""
        secretIDKey: ""
        secretPasswordKey: ""
```

## Cross-Namespace Password

When a given app is created as demonstrated in the previous section, one can optionally have the scoped credentials in that app replicated to the app namespace via the app scoped copyPassword configuration.

- `copyPassword.enabled`: enables or disables the copying of the minio credential secret to another namespace
- `copyPassword.secretName`: the name to give the Kubernetes secret in the other namespace
- `copyPassword.secretIDKey`: the key for the Access Key ID within the Kubernetes secret
- `copyPassword.secretPasswordKey`: the key for the password within the Kubernetes secret
- `copyPassword.user`: the user or "Access Key ID" for the scoped credential

## SSO

Currently SSO for minio is not fully integrated with uds-core. To enable SSO on your deployment, some additional steps are required. First follow the [Minio keycloak setup guide](https://min.io/docs/minio/macos/operations/external-iam/configure-keycloak-identity-management.html) for generating a client in keycloak with the clientid in the format of `<minio-tenant-name>-sso` and configuring the correct protocol mappers and user attribute assignments. Next, in your bundle values file, set `sso.enabled` in the config chart to `true` and provide the client secret via the `identityOpenidClientSecret` config chart value.

## Network Encryption

In line with the UDS philosophy of having the underlying platform meet as many security controls as possible, network encryption at the app layer is disabled in this package. Network encryption is facilitated by Istio mTLS.

## Volume Encryption

In line with the UDS philosophy of having the underlying platform meet as many security controls as possible, volume encryption at the app layer is disabled in this package. Volume encryption should be provided by the underlying storage class being used to provision minio volumes.

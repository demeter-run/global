# Global configuration

This houses the global, shared configuration such as the `dmtr.host` domain
DNS configuration and the Cloudflare load balancing used for creating
connections to each provider.

If you need support in creating a new provider, reach out to @wolf31o2 or the
`#demeter-fabric` channel in the TxPipe Discord.

## Creating a new provider

To create a new provider, you will need to configure the backend and several
variables for terraform.

- `cloudflare_account_id`: Cloudflare account for dmtr.host
- `cloudflare_zone_id`: zone ID for dmtr.host
- `cloudflare_zone_name`: this is `dmtr.host`

## Routing

Each enabled provider/service pair has a separate Cloudflare pool with one
origin. Add providers to `local.demeter_providers` in `cloudflare.tf`; service
`enabled` flags control their membership. Origin addresses, ports and service
monitors remain service-specific. Load balancers use weighted random steering
across healthy provider pools. An optional service `weight`, from 0 to 1, sets
the pool's relative traffic share and defaults to 1. It is not a capacity limit.

The first enabled provider in the list is the service's last-resort fallback.
Cloudflare does not health-check its fallback decision, so keep this provider
suitable for serving the service when all other pools are unhealthy. Reordering
providers changes that fallback; it does not change pool resource keys.

### Migrating existing shared pools

The `moved` blocks retain existing pool IDs under the provider keys selected
from the previous configuration. Keep these blocks after deployment. They map
existing shared pools only; a disabled service with no existing pool needs no
state migration. If a different state has different provider membership, review
these mappings before applying.

Review a saved Terraform plan before deployment. Existing load-balancer
addresses and service monitors should remain in place; shared pools should move
to provider keys and additional provider pools should be created. A retained pool
will lose other providers' origins, so ensure its remaining origin is healthy
during the transition. The refactor enables independent pool steering but does
not configure geography or add new provider locations.

provider "cloudflare" {}

variable "cloudflare_account_id" {
  default = "ac5ad90cf6f83abc85ee304a2bb2de73"
}
variable "cloudflare_zone_id" {
  default = "a4f238868ab16e77e1ba5210cb7f223d"
}
variable "cloudflare_zone_name" {
  default = "dmtr.host"
}

locals {
  cloudflare_zone_names = [
    var.cloudflare_zone_name,
  ]
}

locals {
  # Each API entry may set `weight` (0-1), its relative share of that API's
  # traffic across provider pools; entries without one default to 1.
  demeter_providers = [
    {
      name = "blinklabs-us"
      blockfrost_m1 = {
        enabled = false
        address = "demeter.blinklabs.cloud"
        port    = 3001
        weight  = 1
      }
      kupo_m1 = {
        enabled = true
        address = "demeter.blinklabs.cloud"
        port    = 4442
      }
      ogmios_m1 = {
        enabled = true
        address = "demeter.blinklabs.cloud"
        port    = 3032
      }
      tx_submit_api = {
        enabled = false
        address = "tx-submit-api.blinklabs.cloud"
      }
      utxorpc = {
        enabled = true
        address = "demeter.blinklabs.cloud"
        port    = 3050
      }
    },
    {
      name = "txpipe-m2"
      blockfrost_m1 = {
        enabled = true
        address = "demeter-m2-us1.txpipe.cloud"
        port    = 443
        weight  = 1
      }
      kupo_m1 = {
        enabled = true
        address = "demeter-m2-us1.txpipe.cloud"
        port    = 443
      }
      ogmios_m1 = {
        enabled = true
        address = "all.ogmios-m1.demeter.run"
        port    = 443
      }
      tx_submit_api = {
        enabled = false
        address = "submitapi-m1.demeter.run"
      }
      utxorpc = {
        enabled = false
        address = "demeter-m2-us1.txpipe.cloud"
        port    = 443
      }
    },
  ]
}


# We use for_each on this to expose the domain names in the resource names
resource "cloudflare_zone" "this" {
  for_each = toset(local.cloudflare_zone_names)
  account = {
    id = var.cloudflare_account_id
  }
  name = each.key
}

resource "cloudflare_certificate_pack" "this" {
  zone_id               = cloudflare_zone.this[var.cloudflare_zone_name].id
  certificate_authority = "google"

  // At most 50.
  hosts = [
    "*.dmtr.host",

    // Ogmios
    "*.ogmios-m1.dmtr.host",
    "*.cardano-mainnet-v6.ogmios-m1.dmtr.host",
    "*.cardano-preprod-v6.ogmios-m1.dmtr.host",
    "*.cardano-preview-v6.ogmios-m1.dmtr.host",
    "*.vector-mainnet-v6.ogmios-m1.dmtr.host",
    "*.vector-testnet-v6.ogmios-m1.dmtr.host",
    "*.prime-testnet-v6.ogmios-m1.dmtr.host",
    "*.cardano-mainnet-v7.ogmios-m1.dmtr.host",
    "*.cardano-preprod-v7.ogmios-m1.dmtr.host",
    "*.cardano-preview-v7.ogmios-m1.dmtr.host",

    // Kupo
    "*.kupo-m1.dmtr.host",
    "*.cardano-mainnet-v2.kupo-m1.dmtr.host",
    "*.cardano-preprod-v2.kupo-m1.dmtr.host",
    "*.cardano-preview-v2.kupo-m1.dmtr.host",

    // Blockfrost
    "*.blockfrost-m1.dmtr.host",
    "blockfrost-m1.dmtr.host",
    "*.cardano-mainnet.blockfrost-m1.dmtr.host",
    "*.cardano-preprod.blockfrost-m1.dmtr.host",
    "*.cardano-preview.blockfrost-m1.dmtr.host",
    "*.vector-mainnet.blockfrost-m1.dmtr.host",
    "*.vector-testnet.blockfrost-m1.dmtr.host",

    // DBSync
    "*.dbsync-v3.dmtr.host",

    // U5C
    "*.utxorpc-m1.dmtr.host",
    "*.cardano-mainnet.utxorpc-m1.dmtr.host",
    "*.cardano-preprod.utxorpc-m1.dmtr.host",
    "*.cardano-preview.utxorpc-m1.dmtr.host",

    // Balius

    // TRP
    "*.trp-m1.dmtr.host",

    // Mumak
    "*.mumak-m0.dmtr.host",
  ]
  type              = "advanced"
  validation_method = "txt"
  validity_days     = 90
}

# Kupo
resource "cloudflare_load_balancer_monitor" "kupo_m1_monitor" {
  account_id  = var.cloudflare_account_id
  type        = "https"
  description = "Health Check for Kupo"
  path        = "/dmtr_health"
  # port omitted so each origin is health-checked on its own port (blinklabs-us: 4442, txpipe-m2: 443)
  interval       = 60
  timeout        = 5
  retries        = 2
  method         = "GET"
  expected_codes = "200"
  allow_insecure = true

  header = {
    "Host" = ["all.kupo-m1.demeter.run"]
  }
}

resource "cloudflare_load_balancer_pool" "kupo_m1" {
  for_each = { for p in local.demeter_providers : p.name => p.kupo_m1 if p.kupo_m1.enabled }

  name       = "Kupo-${each.key}"
  account_id = var.cloudflare_account_id
  monitor    = cloudflare_load_balancer_monitor.kupo_m1_monitor.id

  origins = [{
    name    = each.key
    address = each.value.address != "" ? each.value.address : "${each.key}.${var.cloudflare_zone_name}"
    port    = each.value.port != 0 ? each.value.port : null
    weight  = 1
  }]
}

resource "cloudflare_load_balancer" "kupo_m1_splat" {
  zone_id         = var.cloudflare_zone_id
  name            = "*.kupo-m1.${var.cloudflare_zone_name}"
  default_pools   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.kupo_m1[p.name].id if p.kupo_m1.enabled]
  fallback_pool   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.kupo_m1[p.name].id if p.kupo_m1.enabled][0]
  proxied         = true
  steering_policy = "random"

  random_steering = {
    pool_weights = {
      for p in local.demeter_providers : cloudflare_load_balancer_pool.kupo_m1[p.name].id => try(p.kupo_m1.weight, 1)
      if p.kupo_m1.enabled
    }
  }
}

# Ogmios M1 (top-level splat)
resource "cloudflare_load_balancer_monitor" "ogmios_m1_monitor" {
  account_id  = var.cloudflare_account_id
  type        = "https"
  description = "Health check for OgmiosM1"
  path        = "/healthz"
  # port omitted so each origin is health-checked on its own port
  interval       = 60
  timeout        = 5
  retries        = 2
  method         = "GET"
  expected_codes = "200"
  allow_insecure = true

  header = {
    "Host" = ["all.ogmios-m1.demeter.run"]
  }
}

resource "cloudflare_load_balancer_pool" "ogmios_m1" {
  for_each = { for p in local.demeter_providers : p.name => p.ogmios_m1 if p.ogmios_m1.enabled }

  name       = "Ogmios-${each.key}"
  account_id = var.cloudflare_account_id
  monitor    = cloudflare_load_balancer_monitor.ogmios_m1_monitor.id

  origins = [{
    name    = each.key
    address = each.value.address != "" ? each.value.address : "${each.key}.${var.cloudflare_zone_name}"
    port    = each.value.port != 0 ? each.value.port : null
    weight  = 1
  }]
}

resource "cloudflare_load_balancer" "ogmios_m1_splat" {
  zone_id         = var.cloudflare_zone_id
  name            = "*.ogmios-m1.${var.cloudflare_zone_name}"
  default_pools   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.ogmios_m1[p.name].id if p.ogmios_m1.enabled]
  fallback_pool   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.ogmios_m1[p.name].id if p.ogmios_m1.enabled][0]
  proxied         = true
  steering_policy = "random"

  random_steering = {
    pool_weights = {
      for p in local.demeter_providers : cloudflare_load_balancer_pool.ogmios_m1[p.name].id => try(p.ogmios_m1.weight, 1)
      if p.ogmios_m1.enabled
    }
  }
}

# Tx-Submit-API
resource "cloudflare_load_balancer_pool" "tx_submit_api_m1" {
  for_each = { for p in local.demeter_providers : p.name => p.tx_submit_api if p.tx_submit_api.enabled }

  name       = "TxSubmitApiM1-${each.key}"
  account_id = var.cloudflare_account_id
  # Tx Submit has no reliable health monitor configured.

  origins = [{
    name    = each.key
    address = each.value.address != "" ? each.value.address : "${each.key}.${var.cloudflare_zone_name}"
    weight  = 1
  }]
}

resource "cloudflare_load_balancer" "tx_submit_api_m1" {
  count         = anytrue([for p in local.demeter_providers : p.tx_submit_api.enabled]) ? 1 : 0
  zone_id       = var.cloudflare_zone_id
  name          = "*.submitapi-m1.${var.cloudflare_zone_name}"
  default_pools = [for p in local.demeter_providers : cloudflare_load_balancer_pool.tx_submit_api_m1[p.name].id if p.tx_submit_api.enabled]
  # Defer fallback lookup until the optional load balancer has an instance.
  fallback_pool   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.tx_submit_api_m1[p.name].id if p.tx_submit_api.enabled][count.index]
  proxied         = true
  steering_policy = "random"

  random_steering = {
    pool_weights = {
      for p in local.demeter_providers : cloudflare_load_balancer_pool.tx_submit_api_m1[p.name].id => try(p.tx_submit_api.weight, 1)
      if p.tx_submit_api.enabled
    }
  }
}

# Blockfrost
resource "cloudflare_load_balancer_monitor" "blockfrost_m1_monitor" {
  account_id  = var.cloudflare_account_id
  type        = "https"
  description = "Health check for BlockfrostM1"
  path        = "/dmtr_health"
  # port omitted so each origin is health-checked on its own port (blinklabs-us: 3001, txpipe-m2: 443)
  interval       = 60
  timeout        = 5
  retries        = 2
  method         = "GET"
  expected_codes = "200"
  allow_insecure = true

  header = {
    "Host" = ["all.blockfrost-m1.demeter.run"]
  }
}

resource "cloudflare_load_balancer_pool" "blockfrost_m1" {
  for_each = { for p in local.demeter_providers : p.name => p.blockfrost_m1 if p.blockfrost_m1.enabled }

  name       = "Blockfrost-${each.key}"
  account_id = var.cloudflare_account_id
  monitor    = cloudflare_load_balancer_monitor.blockfrost_m1_monitor.id

  origins = [{
    name    = each.key
    address = each.value.address != "" ? each.value.address : "${each.key}.${var.cloudflare_zone_name}"
    port    = each.value.port != 0 ? each.value.port : null
    weight  = 1
  }]
}

resource "cloudflare_load_balancer" "blockfrost_m1_splat" {
  zone_id         = var.cloudflare_zone_id
  name            = "*.blockfrost-m1.${var.cloudflare_zone_name}"
  default_pools   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.blockfrost_m1[p.name].id if p.blockfrost_m1.enabled]
  fallback_pool   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.blockfrost_m1[p.name].id if p.blockfrost_m1.enabled][0]
  proxied         = true
  steering_policy = "random"

  random_steering = {
    pool_weights = {
      for p in local.demeter_providers : cloudflare_load_balancer_pool.blockfrost_m1[p.name].id => try(p.blockfrost_m1.weight, 1)
      if p.blockfrost_m1.enabled
    }
  }
}

# UTxORPC
# port omitted so each origin is health-checked on its own port (blinklabs-us: 3050, txpipe-m2: 443)
resource "cloudflare_load_balancer_monitor" "utxorpc_m1_monitor" {
  count          = anytrue([for p in local.demeter_providers : p.utxorpc.enabled]) ? 1 : 0
  account_id     = var.cloudflare_account_id
  type           = "https"
  description    = "Health check for UtxorpcM1"
  path           = "/dmtr_health"
  interval       = 60
  timeout        = 5
  retries        = 2
  method         = "GET"
  expected_codes = "200"
  allow_insecure = true

  header = {
    "Host" = ["cardano-mainnet.utxorpc-m1.demeter.run"]
  }
}

resource "cloudflare_load_balancer_pool" "utxorpc_m1" {
  for_each = { for p in local.demeter_providers : p.name => p.utxorpc if p.utxorpc.enabled }

  name       = "Utxorpc-${each.key}"
  account_id = var.cloudflare_account_id
  monitor    = cloudflare_load_balancer_monitor.utxorpc_m1_monitor[0].id

  origins = [{
    name    = each.key
    address = each.value.address != "" ? each.value.address : "${each.key}.${var.cloudflare_zone_name}"
    port    = each.value.port != 0 ? each.value.port : null
    weight  = 1
  }]
}

resource "cloudflare_load_balancer" "utxorpc_m1_splat" {
  count         = anytrue([for p in local.demeter_providers : p.utxorpc.enabled]) ? 1 : 0
  zone_id       = var.cloudflare_zone_id
  name          = "*.utxorpc-m1.${var.cloudflare_zone_name}"
  default_pools = [for p in local.demeter_providers : cloudflare_load_balancer_pool.utxorpc_m1[p.name].id if p.utxorpc.enabled]
  # Defer fallback lookup until the optional load balancer has an instance.
  fallback_pool   = [for p in local.demeter_providers : cloudflare_load_balancer_pool.utxorpc_m1[p.name].id if p.utxorpc.enabled][count.index]
  proxied         = true
  steering_policy = "random"

  random_steering = {
    pool_weights = {
      for p in local.demeter_providers : cloudflare_load_balancer_pool.utxorpc_m1[p.name].id => try(p.utxorpc.weight, 1)
      if p.utxorpc.enabled
    }
  }
}

# Keep the existing pool ID on one of its current providers; new providers get new pools.
moved {
  from = cloudflare_load_balancer_pool.kupo_m1
  to   = cloudflare_load_balancer_pool.kupo_m1["blinklabs-us"]
}

moved {
  from = cloudflare_load_balancer_pool.ogmios_m1
  to   = cloudflare_load_balancer_pool.ogmios_m1["blinklabs-us"]
}

moved {
  from = cloudflare_load_balancer_pool.blockfrost_m1
  to   = cloudflare_load_balancer_pool.blockfrost_m1["txpipe-m2"]
}

moved {
  from = cloudflare_load_balancer_pool.utxorpc_m1[0]
  to   = cloudflare_load_balancer_pool.utxorpc_m1["blinklabs-us"]
}

locals {
  env_vars          = yamldecode(file("config.yaml"))
  demeter_providers = local.env_vars.demeter_providers
}

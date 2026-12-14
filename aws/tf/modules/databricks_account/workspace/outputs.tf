output "private_access_settings" {
  description = "Public access, private access level and allowed VPC endpoint IDs of the workspace's private access settings. Null when compute_mode is SERVERLESS."
  value = local.is_serverless ? null : {
    allowed_vpc_endpoint_ids = databricks_mws_private_access_settings.pas[0].allowed_vpc_endpoint_ids
    private_access_level     = databricks_mws_private_access_settings.pas[0].private_access_level
    public_access_enabled    = databricks_mws_private_access_settings.pas[0].public_access_enabled
  }
}

output "workspace_id" {
  description = "Workspace ID."
  value       = databricks_mws_workspaces.workspace.workspace_id
}

output "workspace_url" {
  description = "Workspace URL."
  value       = databricks_mws_workspaces.workspace.workspace_url
}

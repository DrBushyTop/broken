@description('Project workspace ID in full path format (e.g., /subscriptions/.../workspaces/xxx)')
param projectWorkspaceId string

// Extract the GUID part after the last '/'
var workspaceIdGuid = last(split(projectWorkspaceId, '/'))

output workspaceIdGuid string = workspaceIdGuid

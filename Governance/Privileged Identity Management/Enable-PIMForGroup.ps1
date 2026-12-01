<#
.SYNOPSIS
	Enables PIM for Groups on a security group and configures the Member role settings.

.DESCRIPTION
	Updating the PIM role settings of a group onboards the group to PIM for Groups automatically.
	The script configures the Member role settings (notification settings are not changed):

	Activation
	- Activation maximum duration: 4 hours
	- On activation, require: None (no MFA, no authentication context)
	- Require justification on activation
	- No ticket information on activation
	- Require approval to activate (approver group)

	Assignment
	- Allow permanent eligible assignment
	- No permanent active assignment, expire active assignments after 6 months
	- No MFA on active assignment
	- Require justification on active assignment

.PARAMETER GroupId
	Object ID of the security group to enable in PIM.

.PARAMETER ApproverGroupId
	Object ID of the group whose members approve activation requests.

.EXAMPLE
	.\Enable-PIMForGroup.ps1 -GroupId "00000000-0000-0000-0000-000000000000" -ApproverGroupId "11111111-1111-1111-1111-111111111111"

.NOTES
	Author: Christian Frohn
	LinkedIn: https://www.linkedin.com/in/frohn/
	Version: 1.0
	
    Prerequisites: Microsoft.Graph.Authentication module
	Required Permissions: RoleManagementPolicy.ReadWrite.AzureADGroup, Group.Read.All
	Required Role: Privileged Role Administrator (role-assignable groups)

.LINK
	https://learn.microsoft.com/en-us/graph/api/resources/privilegedidentitymanagement-for-groups-api-overview
#>

param (
	[Parameter(Mandatory = $true)]
	[string]$GroupId, # Sample: "00000000-0000-0000-0000-000000000000"

	[Parameter(Mandatory = $true)]
	[string]$ApproverGroupId # Sample: "11111111-1111-1111-1111-111111111111"
)

# Connect to Microsoft Graph
Connect-MgGraph -Scopes "RoleManagementPolicy.ReadWrite.AzureADGroup", "Group.Read.All" -NoWelcome

# Validate groups
try
{
	$Group = Invoke-MgGraphRequest -Method GET -Uri ("https://graph.microsoft.com/v1.0/groups/{0}?`$select=id,displayName,isAssignableToRole" -f $GroupId) -ErrorAction Stop
	$ApproverGroup = Invoke-MgGraphRequest -Method GET -Uri ("https://graph.microsoft.com/v1.0/groups/{0}?`$select=id,displayName" -f $ApproverGroupId) -ErrorAction Stop
}
catch
{
	Write-Host ("ERROR: Unable to find group. {0}" -f $_.Exception.Message) -ForegroundColor Red
	Exit 1
}

Write-Host ("Configuring PIM for group '{0}' with approver group '{1}'" -f $Group.displayName, $ApproverGroup.displayName) -ForegroundColor Green

if (-not $Group.isAssignableToRole)
{
	Write-Host "WARNING: The group is not role-assignable." -ForegroundColor Yellow
}

# Rule definitions for the Member role
$Rules = @(
	@{
		"@odata.type"        = "#microsoft.graph.unifiedRoleManagementPolicyExpirationRule"
		id                   = "Expiration_EndUser_Assignment"
		isExpirationRequired = $true
		maximumDuration      = "PT4H"
		target               = @{ caller = "EndUser"; operations = @("All"); level = "Assignment" }
	}
	@{
		"@odata.type" = "#microsoft.graph.unifiedRoleManagementPolicyEnablementRule"
		id            = "Enablement_EndUser_Assignment"
		enabledRules  = @("Justification")
		target        = @{ caller = "EndUser"; operations = @("All"); level = "Assignment" }
	}
	@{
		"@odata.type" = "#microsoft.graph.unifiedRoleManagementPolicyAuthenticationContextRule"
		id            = "AuthenticationContext_EndUser_Assignment"
		isEnabled     = $false
		claimValue    = ""
		target        = @{ caller = "EndUser"; operations = @("All"); level = "Assignment" }
	}
	@{
		"@odata.type" = "#microsoft.graph.unifiedRoleManagementPolicyApprovalRule"
		id            = "Approval_EndUser_Assignment"
		target        = @{ caller = "EndUser"; operations = @("All"); level = "Assignment" }
		setting       = @{
			isApprovalRequired               = $true
			isApprovalRequiredForExtension   = $false
			isRequestorJustificationRequired = $true
			approvalMode                     = "SingleStage"
			approvalStages                   = @(
				@{
					approvalStageTimeOutInDays      = 1
					isApproverJustificationRequired = $true
					escalationTimeInMinutes         = 0
					isEscalationEnabled             = $false
					primaryApprovers                = @(
						@{
							"@odata.type" = "#microsoft.graph.groupMembers"
							groupId       = $ApproverGroup.id
							description   = $ApproverGroup.displayName
						}
					)
					escalationApprovers             = @()
				}
			)
		}
	}
	@{
		"@odata.type"        = "#microsoft.graph.unifiedRoleManagementPolicyExpirationRule"
		id                   = "Expiration_Admin_Eligibility"
		isExpirationRequired = $false
		maximumDuration      = "P365D"
		target               = @{ caller = "Admin"; operations = @("All"); level = "Eligibility" }
	}
	@{
		"@odata.type"        = "#microsoft.graph.unifiedRoleManagementPolicyExpirationRule"
		id                   = "Expiration_Admin_Assignment"
		isExpirationRequired = $true
		maximumDuration      = "P180D"
		target               = @{ caller = "Admin"; operations = @("All"); level = "Assignment" }
	}
	@{
		"@odata.type" = "#microsoft.graph.unifiedRoleManagementPolicyEnablementRule"
		id            = "Enablement_Admin_Assignment"
		enabledRules  = @("Justification")
		target        = @{ caller = "Admin"; operations = @("All"); level = "Assignment" }
	}
)

# Apply rules
$PolicyFilter = "scopeId eq '{0}' and scopeType eq 'Group' and roleDefinitionId eq 'member'" -f $GroupId

Foreach ($Rule in $Rules)
{
	try
	{
		# Policy ID changes when PIM onboards the group, so look it up before every update
		$PolicyAssignment = Invoke-MgGraphRequest -Method GET -Uri ("https://graph.microsoft.com/v1.0/policies/roleManagementPolicyAssignments?`$filter={0}" -f $PolicyFilter) -ErrorAction Stop
		$PolicyId = $PolicyAssignment.value[0].policyId

		$Uri = "https://graph.microsoft.com/v1.0/policies/roleManagementPolicies/{0}/rules/{1}" -f $PolicyId, $Rule.id
		Invoke-MgGraphRequest -Method PATCH -Uri $Uri -Body ($Rule | ConvertTo-Json -Depth 10) -ContentType "application/json" -ErrorAction Stop
		Write-Host ("Updated rule {0}" -f $Rule.id) -ForegroundColor Yellow
	}
	catch
	{
		Write-Host ("ERROR: Failed to update rule {0}. {1}" -f $Rule.id, $_.Exception.Message) -ForegroundColor Red
		Exit 1
	}
}

Write-Host ("PIM for Groups enabled and Member role settings configured for '{0}'" -f $Group.displayName) -ForegroundColor Cyan

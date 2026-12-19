# Find deleted users that still have an access package assigned

Connect-MgGraph -Scopes "Directory.Read.All", "EntitlementManagement.ReadWrite.All" -NoWelcome

# Get all assignments that are not expired (delivered, delivering, partiallyDelivered, deliveryFailed etc.)
Write-Host "Getting access package assignments..." -ForegroundColor Yellow
$Assignments = Get-MgEntitlementManagementAssignment -All -ExpandProperty "target", "accessPackage" | Where-Object { $_.State -ne "expired" }

$TargetIds = @($Assignments | ForEach-Object { $_.Target.ObjectId } | Where-Object { $_ } | Select-Object -Unique)

# Check which assigned users still exist
Write-Host ("Checking {0} assigned users in Entra ID..." -f $TargetIds.Count) -ForegroundColor Yellow
$ExistingIds = @{}
For ($Index = 0; $Index -lt $TargetIds.Count; $Index += 1000)
{
	$Batch = $TargetIds[$Index..([Math]::Min($Index + 999, $TargetIds.Count - 1))]
	$Body = @{ ids = @($Batch) } | ConvertTo-Json

	$Response = Invoke-MgGraphRequest -Method POST -Uri "https://graph.microsoft.com/v1.0/directoryObjects/getByIds" -Body $Body -ContentType "application/json"
	Foreach ($Object in $Response.value)
	{
		$ExistingIds[$Object.id] = $true
	}
}

$AllDeletedUsers = @()

Foreach ($Assignment in $Assignments)
{
	$ObjectId = $Assignment.Target.ObjectId

	if ([string]::IsNullOrEmpty($ObjectId) -or $ExistingIds.ContainsKey($ObjectId))
	{
		continue
	}

	$AllDeletedUsers += [PSCustomObject]@{
		AccessPackage     = $Assignment.AccessPackage.DisplayName
		AccessPackageId   = $Assignment.AccessPackage.Id
		UserDisplayName   = $Assignment.Target.DisplayName
		UserPrincipalName = $Assignment.Target.PrincipalName
		UserObjectId      = $ObjectId
		AssignmentState   = $Assignment.State
		AssignmentId      = $Assignment.Id
	}

	Write-Host ("Found deleted user: {0} in {1} ({2})" -f $Assignment.Target.DisplayName, $Assignment.AccessPackage.DisplayName, $Assignment.State) -ForegroundColor Red
}

if ($AllDeletedUsers.Count -gt 0)
{
	Write-Host ("`nTotal assignments for deleted users found: {0}" -f $AllDeletedUsers.Count) -ForegroundColor Yellow

	# Display summary by access package
	Write-Host "`nDeleted Users Summary:" -ForegroundColor Cyan
	$AllDeletedUsers | Group-Object AccessPackage | ForEach-Object {
		Write-Host (" • {0}: {1} deleted users" -f $_.Name, $_.Count) -ForegroundColor White
	}

	# Ask for confirmation before deleting assignments
	Write-Host "`n" -NoNewline
	$Confirmation = Read-Host "Do you want to remove the access package assignments for these deleted users? (yes/no)"

	if ($Confirmation -in @("yes", "y"))
	{
		Write-Host "`nRemoving access package assignments..." -ForegroundColor Cyan

		Foreach ($DeletedUser in $AllDeletedUsers)
		{
			try
			{
				$RemoveParams = @{
					requestType = "adminRemove"
					assignment  = @{ id = $DeletedUser.AssignmentId }
				}

				$null = New-MgEntitlementManagementAssignmentRequest -BodyParameter $RemoveParams -ErrorAction Stop
				Write-Host (" Removed '{0}' from access package '{1}'" -f $DeletedUser.UserDisplayName, $DeletedUser.AccessPackage) -ForegroundColor Green
			}
			catch
			{
				Write-Host (" Failed to remove '{0}' from '{1}': {2}" -f $DeletedUser.UserDisplayName, $DeletedUser.AccessPackage, $_.Exception.Message) -ForegroundColor Red
			}
		}

		Write-Host ("`nCleanup completed. Total assignments processed: {0}" -f $AllDeletedUsers.Count) -ForegroundColor Green
	}
	else
	{
		Write-Host "`nCleanup cancelled. No assignments were removed." -ForegroundColor Yellow
	}
}
else
{
	Write-Host "`nNo deleted users with access package assignments found." -ForegroundColor Green
}

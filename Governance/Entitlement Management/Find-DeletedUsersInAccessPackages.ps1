# Find deleted users that still have an access package assigned

Connect-MgGraph -Scopes "User.Read.All", "EntitlementManagement.ReadWrite.All" -NoWelcome

# Get all access packages
$AccessPackages = Get-MgEntitlementManagementAccessPackage -All

$AllDeletedUsers = @()

Write-Host "Checking access packages for deleted users..." -ForegroundColor Yellow

Foreach ($AccessPackage in $AccessPackages)
{
	$Assignments = Get-MgEntitlementManagementAssignment -AccessPackageId $AccessPackage.Id -ExpandProperty target -All | Where-Object { $_.State -eq "Delivered" }

	Foreach ($Assignment in $Assignments)
	{
		$ObjectId = $Assignment.Target.ObjectId
		$DisplayName = $Assignment.Target.DisplayName
		$IsDeleted = $false

		# Skip service principals and assignments without an object ID
		if ([string]::IsNullOrEmpty($ObjectId) -or $Assignment.Target.SubjectType -eq "servicePrincipal")
		{
			continue
		}

		# Check if User still exists
		try
		{
			$null = Get-MgUser -UserId $ObjectId -ErrorAction Stop
		}
		catch
		{
			$IsDeleted = $true
		}

		if ($IsDeleted)
		{
			$AllDeletedUsers += [PSCustomObject]@{
				AccessPackage     = $AccessPackage.DisplayName
				AccessPackageId   = $AccessPackage.Id
				UserDisplayName   = $DisplayName
				UserPrincipalName = $Assignment.Target.PrincipalName
				UserObjectId      = $ObjectId
				AssignmentId      = $Assignment.Id
			}

			Write-Host ("Found deleted user: {0} in {1}" -f $DisplayName, $AccessPackage.DisplayName) -ForegroundColor Red
		}
	}
}

if ($AllDeletedUsers.Count -gt 0)
{
	Write-Host ("`nTotal assignments for deleted users found: {0}" -f $AllDeletedUsers.Count) -ForegroundColor Yellow

	# Display summary by access package
	Write-Host "`nDeleted Users Summary:" -ForegroundColor Cyan
	$AllDeletedUsers | Group-Object AccessPackage | ForEach-Object {
		Write-Host (" • {0}: {1} deleted users" -f $_.Name, $_.Count) -ForegroundColor White
	}

	# Ask for confirmation before proceeding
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

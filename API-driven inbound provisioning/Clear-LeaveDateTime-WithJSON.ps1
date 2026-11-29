# App registration details
$ClientID = ""
$ClientSecret = "" 
$TenantID = ""

# Provisioning API endpoint
$InboundProvisioningAPIEndpoint = ""

# JSON Payload for clearing LeaveDate
$JsonPayload = @'
{
	"schemas": ["urn:ietf:params:scim:api:messages:2.0:BulkRequest"],
	"Operations": [{
		"method": "POST",
		"bulkId": "8fe2491a-548b-41dc-8853-fe81fe2f6b7f",
		"path": "/Users",
		"data": {
			"schemas": [
				"urn:ietf:params:scim:schemas:core:2.0:User",
				"urn:ietf:params:scim:schemas:extension:CustomExtensionName:2.0:User"
			],
			"externalId": "01",
            "userName": "aw@christianfrohn.dk",
			"urn:ietf:params:scim:schemas:extension:CustomExtensionName:2.0:User": {
				"LeaveDate": null
			}
		}
	}]
}
'@

# Get access token
$TokenParams = @{
	Uri         = ("https://login.microsoftonline.com/{0}/oauth2/v2.0/token" -f $TenantID)
	Method      = 'POST'
	Body        = @{
		client_id     = $ClientID
		scope         = 'https://graph.microsoft.com/.default'
		client_secret = $ClientSecret
		grant_type    = 'client_credentials'
	}
	ContentType = 'application/x-www-form-urlencoded'
}

try
{
	$AccessTokenResponse = Invoke-RestMethod @TokenParams -ErrorAction Stop
}
catch
{
	Write-Host ("ERROR: Failed to get access token: {0}" -f $_.Exception.Message) -ForegroundColor Red
	Exit 1
}

# Send payload to the provisioning endpoint
$BulkUploadParams = @{
	Uri     = $InboundProvisioningAPIEndpoint
	Method  = 'POST'
	Headers = @{
		'Authorization' = ("Bearer {0}" -f $AccessTokenResponse.access_token)
		'Content-Type'  = 'application/scim+json'
	}
	Body    = ([System.Text.Encoding]::UTF8.GetBytes($JsonPayload))
}

$Response = Invoke-RestMethod @BulkUploadParams -ErrorAction Stop
Write-Host "Bulk request accepted." -ForegroundColor Green
$Response
